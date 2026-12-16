#define _DEFAULT_SOURCE

#include <errno.h>
#include <poll.h>
#include <pty.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

/*
 * Transparent PTY proxy for agy under Ghostty.
 *
 * Rewrites Ghostty's DECRPM capability response for DEC private mode 2027
 * (Unicode grapheme clustering):
 *   \x1b[?2027;[123]$y  ->  \x1b[?2027;0$y
 *
 * Why: Ghostty places Bengali spacing vowel signs (Mc) and post-virama
 * consonants across separate grid cells (WcWidth), whereas agy switches to
 * rivo/uniseg GraphemeWidth whenever mode 2027 is advertised as supported.
 * Reporting mode 2027 as unrecognized keeps agy on WcWidth so its cursor,
 * wrapping, and rendering widths match Ghostty 1:1.
 */

#define ESC 0x1b
#define ESC_FLUSH_TIMEOUT_MS 15

static volatile sig_atomic_t g_got_winch = 0;
static volatile sig_atomic_t g_got_chld = 0;
static volatile sig_atomic_t g_term_sig = 0;

static struct termios g_orig_termios;
static int g_termios_saved = 0;

static void on_winch(int sig) {
  (void)sig;
  g_got_winch = 1;
}

static void on_chld(int sig) {
  (void)sig;
  g_got_chld = 1;
}

static void on_term(int sig) {
  g_term_sig = sig;
}

static void restore_termios(void) {
  if (g_termios_saved) {
    tcsetattr(STDIN_FILENO, TCSANOW, &g_orig_termios);
  }
}

static int64_t now_ms(void) {
  struct timespec ts;
  if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
    return 0;
  }
  return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000);
}

static int write_all(int fd, const unsigned char *buf, size_t len) {
  size_t off = 0;
  while (off < len) {
    ssize_t w = write(fd, buf + off, len - off);
    if (w > 0) {
      off += (size_t)w;
    } else if (w < 0 && errno == EINTR) {
      continue;
    } else {
      return -1;
    }
  }
  return 0;
}

static void sync_winsize(int master_fd) {
  struct winsize ws;
  if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0) {
    ioctl(master_fd, TIOCSWINSZ, &ws);
  }
}

typedef struct {
  unsigned char prefix[16];
  size_t prefix_len;
  int64_t deadline_ms;
} DecrpmFilter;

static int flush_prefix(int master_fd, DecrpmFilter *f) {
  if (f->prefix_len == 0) {
    return 0;
  }
  int rc = write_all(master_fd, f->prefix, f->prefix_len);
  f->prefix_len = 0;
  return rc;
}

static int filter_feed(int master_fd, DecrpmFilter *f, const unsigned char *in, size_t n) {
  static const unsigned char pat_head[7] = {ESC, '[', '?', '2', '0', '2', '7'};
  unsigned char out[4096];
  size_t out_len = 0;

  for (size_t i = 0; i < n; i++) {
    unsigned char c = in[i];

  reprocess:
    if (f->prefix_len < sizeof(pat_head)) {
      if (c == pat_head[f->prefix_len]) {
        f->prefix[f->prefix_len++] = c;
        if (f->prefix_len == 1) {
          f->deadline_ms = now_ms() + ESC_FLUSH_TIMEOUT_MS;
        }
        continue;
      }
    } else if (f->prefix_len == 7) {
      if (c == ';') {
        f->prefix[f->prefix_len++] = c;
        continue;
      }
    } else if (f->prefix_len == 8) {
      if (c == '1' || c == '2' || c == '3') {
        f->prefix[f->prefix_len++] = c;
        continue;
      }
    } else if (f->prefix_len == 9) {
      if (c == '$') {
        f->prefix[f->prefix_len++] = c;
        continue;
      }
    } else if (f->prefix_len == 10) {
      if (c == 'y') {
        /* Rewrite supported mode 2027 status (1/2/3) to 0 (unrecognized). */
        f->prefix[8] = '0';
        f->prefix[f->prefix_len++] = c;
        if (out_len + f->prefix_len > sizeof(out)) {
          if (write_all(master_fd, out, out_len) < 0) return -1;
          out_len = 0;
        }
        memcpy(out + out_len, f->prefix, f->prefix_len);
        out_len += f->prefix_len;
        f->prefix_len = 0;
        continue;
      }
    }

    if (f->prefix_len > 0) {
      if (out_len + f->prefix_len > sizeof(out)) {
        if (write_all(master_fd, out, out_len) < 0) return -1;
        out_len = 0;
      }
      memcpy(out + out_len, f->prefix, f->prefix_len);
      out_len += f->prefix_len;
      f->prefix_len = 0;
      goto reprocess;
    }

    if (out_len == sizeof(out)) {
      if (write_all(master_fd, out, out_len) < 0) return -1;
      out_len = 0;
    }
    out[out_len++] = c;
  }

  if (out_len > 0) {
    if (write_all(master_fd, out, out_len) < 0) return -1;
  }
  return 0;
}

static void install_signal(int sig, void (*handler)(int)) {
  struct sigaction sa;
  memset(&sa, 0, sizeof(sa));
  sa.sa_handler = handler;
  sigemptyset(&sa.sa_mask);
  sa.sa_flags = 0;
  sigaction(sig, &sa, NULL);
}

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: %s <program> [args...]\n", argv[0]);
    return 2;
  }

  if (!isatty(STDIN_FILENO) || !isatty(STDOUT_FILENO)) {
    execvp(argv[1], &argv[1]);
    perror("execvp");
    return 127;
  }

  if (tcgetattr(STDIN_FILENO, &g_orig_termios) == 0) {
    g_termios_saved = 1;
    atexit(restore_termios);
  }

  struct winsize ws;
  int has_ws = (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0);

  int master_fd = -1;
  int slave_fd = -1;
  if (openpty(&master_fd, &slave_fd, NULL, g_termios_saved ? &g_orig_termios : NULL,
              has_ws ? &ws : NULL) != 0) {
    perror("openpty");
    execvp(argv[1], &argv[1]);
    return 127;
  }

  install_signal(SIGWINCH, on_winch);
  install_signal(SIGCHLD, on_chld);
  install_signal(SIGTERM, on_term);
  install_signal(SIGHUP, on_term);
  install_signal(SIGQUIT, on_term);
  install_signal(SIGPIPE, SIG_IGN);

  pid_t child = fork();
  if (child < 0) {
    perror("fork");
    close(master_fd);
    close(slave_fd);
    return 1;
  }

  if (child == 0) {
    close(master_fd);
    install_signal(SIGWINCH, SIG_DFL);
    install_signal(SIGCHLD, SIG_DFL);
    install_signal(SIGTERM, SIG_DFL);
    install_signal(SIGHUP, SIG_DFL);
    install_signal(SIGQUIT, SIG_DFL);
    install_signal(SIGPIPE, SIG_DFL);

    if (setsid() < 0) {
      _exit(127);
    }
    ioctl(slave_fd, TIOCSCTTY, 0);
    dup2(slave_fd, STDIN_FILENO);
    dup2(slave_fd, STDOUT_FILENO);
    dup2(slave_fd, STDERR_FILENO);
    if (slave_fd > STDERR_FILENO) {
      close(slave_fd);
    }
    execvp(argv[1], &argv[1]);
    perror("execvp");
    _exit(127);
  }

  close(slave_fd);

  struct termios raw_termios;
  if (g_termios_saved) {
    raw_termios = g_orig_termios;
    cfmakeraw(&raw_termios);
    tcsetattr(STDIN_FILENO, TCSANOW, &raw_termios);
  }

  DecrpmFilter filter;
  memset(&filter, 0, sizeof(filter));

  int master_open = 1;
  int stdin_open = 1;
  int child_done = 0;
  int child_status = 0;
  int forwarded_term = 0;
  unsigned char buf[8192];

  while (master_open) {
    if (g_got_winch) {
      g_got_winch = 0;
      sync_winsize(master_fd);
    }

    if (g_term_sig && !forwarded_term) {
      forwarded_term = 1;
      kill(child, g_term_sig);
    }

    if (g_got_chld) {
      g_got_chld = 0;
      int st = 0;
      pid_t w = waitpid(child, &st, WNOHANG | WUNTRACED);
      if (w == child) {
        if (WIFSTOPPED(st)) {
          restore_termios();
          raise(SIGSTOP);
          if (g_termios_saved) {
            tcsetattr(STDIN_FILENO, TCSANOW, &raw_termios);
          }
          sync_winsize(master_fd);
          kill(child, SIGCONT);
        } else {
          child_done = 1;
          child_status = st;
        }
      }
    }

    int timeout_ms = -1;
    if (filter.prefix_len > 0) {
      int64_t rem = filter.deadline_ms - now_ms();
      if (rem <= 0) {
        flush_prefix(master_fd, &filter);
      } else {
        timeout_ms = (int)rem;
      }
    }

    struct pollfd pfds[2];
    nfds_t nfds = 0;
    pfds[nfds].fd = master_fd;
    pfds[nfds].events = POLLIN;
    pfds[nfds].revents = 0;
    nfds++;

    int stdin_idx = -1;
    if (stdin_open) {
      stdin_idx = (int)nfds;
      pfds[nfds].fd = STDIN_FILENO;
      pfds[nfds].events = POLLIN;
      pfds[nfds].revents = 0;
      nfds++;
    }

    int pr = poll(pfds, nfds, timeout_ms);
    if (pr < 0) {
      if (errno == EINTR) {
        continue;
      }
      break;
    }

    if (pr == 0 && filter.prefix_len > 0) {
      flush_prefix(master_fd, &filter);
      continue;
    }

    if (pfds[0].revents & POLLIN) {
      ssize_t n = read(master_fd, buf, sizeof(buf));
      if (n > 0) {
        if (write_all(STDOUT_FILENO, buf, (size_t)n) < 0) {
          master_open = 0;
        }
      } else if (n == 0 || (errno != EINTR && errno != EAGAIN)) {
        master_open = 0;
      }
    } else if (pfds[0].revents & (POLLHUP | POLLERR | POLLNVAL)) {
      master_open = 0;
    }

    if (stdin_idx >= 0) {
      short rev = pfds[stdin_idx].revents;
      if (rev & POLLIN) {
        ssize_t n = read(STDIN_FILENO, buf, sizeof(buf));
        if (n > 0) {
          if (filter_feed(master_fd, &filter, buf, (size_t)n) < 0) {
            stdin_open = 0;
          }
        } else if (n == 0 || (errno != EINTR && errno != EAGAIN)) {
          flush_prefix(master_fd, &filter);
          stdin_open = 0;
        }
      } else if (rev & (POLLHUP | POLLERR | POLLNVAL)) {
        flush_prefix(master_fd, &filter);
        stdin_open = 0;
      }
    }
  }

  close(master_fd);
  restore_termios();

  while (!child_done) {
    pid_t w = waitpid(child, &child_status, 0);
    if (w == child) {
      child_done = 1;
    } else if (w < 0 && errno != EINTR) {
      break;
    }
  }

  if (child_done) {
    if (WIFEXITED(child_status)) {
      return WEXITSTATUS(child_status);
    }
    if (WIFSIGNALED(child_status)) {
      return 128 + WTERMSIG(child_status);
    }
  }
  return 1;
}
