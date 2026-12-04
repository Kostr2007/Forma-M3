# Проверка каталога без графического сеанса

Из корня репозитория, с Qt Core 6.7+, CMake и C++:

```sh
cmake -S tests/catalog-core -B build/catalog-core
cmake --build build/catalog-core
ctest --test-dir build/catalog-core --output-on-failure
```

Или с зафиксированной версией Qt из flake, без установки (добавьте `--offline`, если зависимости уже в кэше):

```sh
nix --extra-experimental-features 'nix-command flakes' build --impure --no-link -L --file tests/catalog-core
```

Проверяются отзывчивость цикла событий во время индексации, актуальность очереди поиска, `pending`, кириллица, отбрасывание невидимых ярлыков и запрет обычных файловых путей. Программы не запускаются. Все ярлыки встроены как ресурсы; временный файл только проверяет, что доступ к нему через каталог невозможен.
