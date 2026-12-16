# Ensure ~/.local/bin is on PATH without shadowing ~/.local/share/anik-overrides/bin.
_anik_overrides="$HOME/.local/share/anik-overrides/bin"
_anik_local_bin="$HOME/.local/bin"
_anik_alt_bin="$HOME/.local/share/../bin"

case ":${PATH:-}:" in
  *":$_anik_local_bin:"*) ;;
  *) export PATH="${PATH:+$PATH:}$_anik_local_bin" ;;
esac

if [ -d "$_anik_overrides" ]; then
  _anik_p=":$PATH:"
  case "$_anik_p" in
    *":$_anik_overrides:"*)
      _anik_before="${_anik_p%%":$_anik_overrides:"*}:"
      case "$_anik_before" in
        *":$_anik_local_bin:"*|*":$_anik_alt_bin:"*)
          while :; do
            case "$_anik_p" in
              *":$_anik_overrides:"*)
                _anik_p="${_anik_p%%":$_anik_overrides:"*}:${_anik_p#*":$_anik_overrides:"}"
                ;;
              *) break ;;
            esac
          done
          _anik_p="${_anik_p#:}"
          _anik_p="${_anik_p%:}"
          export PATH="$_anik_overrides${_anik_p:+:$_anik_p}"
          ;;
      esac
      unset _anik_before
      ;;
    *)
      export PATH="$_anik_overrides${PATH:+:$PATH}"
      ;;
  esac
  unset _anik_p
fi

unset _anik_overrides _anik_local_bin _anik_alt_bin
