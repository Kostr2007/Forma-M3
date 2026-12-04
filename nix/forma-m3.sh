#!@shell@
set -eu
entry='@out@/share/forma-m3/index.html'
workspace='@out@/share/forma-m3/workspace.html'
case "$#:${1-}" in
  0:) exec '@xdgOpen@' "$entry" ;;
  1:--workspace) exec '@xdgOpen@' "$workspace" ;;
  1:--print-path) printf '%s\n' "$entry" ;;
  1:--workspace-path) printf '%s\n' "$workspace" ;;
  1:--help|1:-h)
    printf '%s\n' 'Forma M3: локальный предпросмотр без системных действий.' 'Использование: forma-m3 [--workspace|--print-path|--workspace-path|--help]'
    ;;
  *)
    printf '%s\n' 'Использование: forma-m3 [--workspace|--print-path|--workspace-path|--help]' >&2
    exit 2
    ;;
esac
