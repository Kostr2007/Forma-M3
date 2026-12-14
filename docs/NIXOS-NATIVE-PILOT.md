# Forma на NixOS и i3/X11

## Запуск

Для отдельного запуска откройте терминал в корне репозитория и выполните `nix run .#demo`. В верхней части экрана появится плашка. Нажмите «Столы». Чтобы завершить демо, вернитесь в терминал и нажмите Ctrl+C.

Для запуска с общим экземпляром на этом X-дисплее используйте команду ниже. При первом запуске Nix может загрузить зависимости.

~~~bash
nix run --no-write-lock-file 'path:.#forma-workspace-panel' -- --anchor
~~~

Переключите стол и выберите «Вернуться к задаче» или нажмите Alt и клавишу грависа. Панель возвращается в то же окно, если оно ещё открыто. Esc сразу освобождает ввод. Повторный клик по «Столы» разворачивает контур, даже если он ещё закрывается. Для выхода из экземпляра с плашкой выполните из того же дерева.

~~~bash
nix run --no-write-lock-file 'path:.#forma-workspace-panel' -- --quit
~~~

Обычный запуск открывает панель без плашки. При уже работающей Forma команда отправляет запрос в экземпляр текущего X-дисплея. Он сохраняет настройки, с которыми запущен. `--reduced-motion` включает уменьшенное движение нового экземпляра. `--probe` проверяет доступность i3 и печатает диагностические счётчики. `--quit` завершает экземпляр текущего дисплея. Независимую пробу с `--standalone` завершите через Ctrl+C в её терминале.

## Подключение компонентов

Импортируйте `inputs.forma.homeManagerModules.default` для своего пользователя или `inputs.forma.nixosModules.default` для системной установки. Используйте один способ установки. Компоненты включаются независимо и по умолчанию выключены.

~~~nix
programs.forma-m3.native.components = {
  workspaces.enable = true;
  shelf.enable = false;
  quickSettings.enable = false;
  layouts.enable = false;
  overview.enable = false;
  power.enable = false;
  calendar.enable = false;
  network.enable = false;
  sound.enable = false;
  notifications.enable = false;
  controls.enable = false;
};
~~~

Откройте «Forma» из меню приложений или выполните `forma-native --anchor`. Опция `programs.forma-m3.workspacePilot.enable` также включает рабочие столы для прежних конфигураций. Прямой запуск всех поверхностей из рабочего дерева:

~~~bash
nix run --no-write-lock-file 'path:.#forma-workspace-panel' -- \
  --anchor --components workspaces,shelf,quickSettings,layouts,overview,power
~~~

- **Полка и поиск.** Каталог берётся из локальных записей приложений. Действие «Запустить» использует запись приложения, действие «Вернуться» адресует конкретное открытое окно.
- **Быстрые настройки.** Цвет, уменьшенное движение и звуки управляют Forma. Реальное управление сетью требует отдельного включения `programs.forma-m3.native.allowNetworkControl` или флага `--allow-network-control`.
- **Раскладки.** 50/50 и 65/35 переставляют границу ближайшей подходящей пары плиток на одном выходе. Поддерживаются вложенные ветки с двумя видимыми сторонами. «Одно окно» использует полноэкранный режим выбранного окна. «Вернуть окна» снимает этот режим. Фокус в меню и выбор предпросмотра можно менять до применения.
- **Обзор и рабочие столы.** Обзор показывает окна и их рабочие столы через IPC. След хранит точное окно перехода внутри Forma и зависит от текущей сессии i3.
- **Питание.** По умолчанию подтверждение имитирует действие. Доступ реальных действий требует явной опции `programs.forma-m3.native.allowPowerActions` или флага `--allow-power-actions`. Для тестов и демонстрации оставляйте их выключенными.

## Запуск вместе с пользовательской сессией i3

Переход от отдельной плашки к верхней панели с календарём, системными кнопками и Rofi описан в [руководстве по настройке рабочего стола](desktop.md).

В Home Manager включите `programs.forma-m3.native.i3Session.enable = true;` вместе с нужными компонентами. Служба `forma-native.service` входит в уже существующий `i3-session.target` и запускается при наличии `DISPLAY` и `XDG_SESSION_TYPE=x11`. Плашка в покое оставляет фокус текущему окну. Обновления списков идут по событиям i3.

Для отдельного пользовательского пилота `.#forma-i3-session` собирает ту же службу и обёртку всех одиннадцати компонентов. Переключение Wi-Fi и реальные действия питания выключены. Закрепите сборку отдельным Nix out-link и подключите её `.service` к пользовательскому менеджеру через `~/.config/systemd/user/forma-native.service`. После свежего бэкапа затронутых путей выполните `systemctl --user enable --now forma-native.service`. Для отката штатно отключите службу и восстановите либо удалите её ссылки из сохранённого списка путей.

Для переноса такого пилота под управление встроенного Home Manager удалите ссылки пилота через его скрипт отката, подключите `nix/home-module.nix` в конфигурацию своего пользователя и выполните `sudo nixos-rebuild switch --flake /etc/nixos#nixos` из обычного терминала. Системный dry-build перед активацией покажет остальные изменения поколения.

## Сборка и безопасная проба

~~~bash
nix build --offline --no-link --no-write-lock-file 'path:.#forma-workspace-panel'
nix build --offline --no-link --no-write-lock-file \
  'path:.#checks.x86_64-linux.native-modules'
~~~

Проверяйте сначала на отдельном Xvfb с тестовым i3 и синтетическими окнами. `tests/workspace-native-x11.py` проверяет переключение столов и точный возврат. `tests/workspace-native-layout-x11.py` проверяет раскладки, отмену и ограничения. `tests/workspace-native-desktop-x11.py` использует тестовые записи приложений, отдельные настройки и симуляцию питания. Передайте скрипту путь к собранному исполняемому файлу. Обычный запуск из рабочего дерева требует только закрыть экземпляр для отката. На приватном рабочем столе используйте `--probe` для чтения счётчиков и отдельный запуск для визуальной пробы. Для записи используйте только синтетические окна.

Модули устанавливают команды и пункты запуска. Действующие сочетания Super+Space и Super+Esc, автозапуск, генерируемые включения i3 и настройки Picom управляются текущей конфигурацией. После подготовки локальной интеграции соберите профиль или системный closure без активации и проверьте его diff. На данном хосте системный dry-run можно выполнить так:

~~~bash
nix build --dry-run --no-write-lock-file \
  'path:/etc/nixos#nixosConfigurations.nixos.config.system.build.toplevel'
~~~

## Критерий для единой панели i3

Содержимое определяет размеры поверхности. Высота ограничивается доступным пространством экрана, а лишние строки остаются доступны через внутреннюю прокрутку. Клавиатурный фокус прокручивает пункт целиком в видимую область. Длинные однострочные подписи сокращаются видимым многоточием. Обрезанная маской буква считается дефектом. Контур начинает движение под центром кнопки. Заголовок и первый ряд появляются, когда для них целиком хватает места, а управление включается после посадки.

Проверка `tests/forma-adaptive-x11.py` использует синтетические окна в Xvfb/i3. Режимы `capture` и `measure` запускаются отдельно. В кадрах проверяются узкая и широкая ширина, длинная кириллица, крайние якоря и масштаб Qt 1,25. Режим `--offset` подаёт геометрии панели синтетический прямоугольник со смещённым началом координат. Открытие и Escape сохраняют прямоугольник окна i3.

## Резервная копия и откат после активации

Перед изменением живой конфигурации создайте свежую приватную копию. Сохраните поколения системы, Home Manager и пользовательского профиля. Эти команды рассчитаны на m3/i3 этого хоста:

~~~bash
install -d -m 700 "$HOME/Backups/Forma"
backup="$(mktemp -d "$HOME/Backups/Forma/pre-native-$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}"
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/profile"

tar -czf "$backup/nixos-config.tar.gz" -C /etc nixos
tar -czf "$backup/i3-user-config.tar.gz" -C "$config_dir" i3
tar -czf "$backup/m3-generated.tar.gz" -C "$cache_dir/m3" i3 picom.conf
cp -L "$config_dir/i3/config" "$backup/i3-config-effective"
i3-msg -t get_version > "$backup/i3-loaded-config.json"
nix profile list --profile "$profile" --json > "$backup/nix-profile.json"
nix profile history --profile "$profile" > "$backup/nix-profile-history.txt"
{
  readlink /nix/var/nix/profiles/system
  readlink -f /run/current-system
  readlink "$profile"
  readlink -f "$config_dir/i3/config"
  systemctl show "home-manager-$USER.service" -p ExecStart
} > "$backup/generations.txt"
(
  cd "$backup" &&
  sha256sum -- *.tar.gz *.txt *.json i3-config-effective > SHA256SUMS &&
  sha256sum -c SHA256SUMS &&
  tar -tzf nixos-config.tar.gz >/dev/null &&
  tar -tzf i3-user-config.tar.gz >/dev/null &&
  tar -tzf m3-generated.tar.gz >/dev/null
)
i3 -C -c "$config_dir/i3/config"
~~~

Восстанавливайте из копии только файлы, затронутые согласованной активацией. Для возврата пользовательского Nix-профиля используйте `nix profile rollback --profile "$profile" --to НОМЕР` со свежим номером из `generations.txt`. Если Home Manager встроен в NixOS, поколение системы восстанавливает связанный с ним пользовательский профиль Home Manager. Для системного отката после отдельного согласования укажите сохранённый номер:

~~~bash
sudo nix-env --profile /nix/var/nix/profiles/system --switch-generation НОМЕР
sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch
~~~
