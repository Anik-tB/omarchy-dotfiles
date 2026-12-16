#
# ~/.bash_profile
#

[[ -f ~/.bashrc ]] && . ~/.bashrc

. "$HOME/.cargo/env"

# Keep ~/.local/bin behind ~/.local/share/anik-overrides/bin so wrappers like agy stay active.
if [ -r "$HOME/.local/share/anik-overrides/lib/ensure-path.sh" ]; then
  . "$HOME/.local/share/anik-overrides/lib/ensure-path.sh"
else
  case ":${PATH:-}:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="${PATH:+$PATH:}$HOME/.local/bin" ;;
  esac
fi
