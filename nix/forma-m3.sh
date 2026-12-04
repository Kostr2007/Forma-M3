#!@shell@
set -eu
entry='@out@/share/forma-m3/index.html'
case "$#:${1-}" in
  0:) exec '@xdgOpen@' "$entry" ;;
  1:--print-path) printf '%s\n' "$entry" ;;
  1:--help|1:-h)
    printf '%s\n'       'Forma M3: локальный предпросмотр, не меняет настройки и не выполняет действия питания.'       'Использование: forma-m3 [--print-path|--help]'
    ;;
  *)
    printf '%s\n' 'Использование: forma-m3 [--print-path|--help]' >&2
    exit 2
    ;;
esac
