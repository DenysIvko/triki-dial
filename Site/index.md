# Triki Dial - jak używać Triki z Żabki na komputerze

[Triki Dial](https://triki.kivdra.com/) to bezpłatna aplikacja na macOS i Windows. Łączy się przez Bluetooth Low Energy (BLE) z fizycznym kontrolerem Triki z Żabki. Obracając kapsel, możesz wybierać aplikacje, otwierać strony, uruchamiać skróty klawiaturowe i sterować muzyką.

Aplikację stworzył [Denys Ivko z Kivdra](https://kivdra.com/about/). Jest to niezależny projekt, bez powiązań z Żabką. Informacje o samym kontrolerze znajdziesz na [stronie Triki od Żabki](https://triki.zabka.pl/).

## Pobieranie i instalacja

- [macOS 14 lub nowszy, Apple silicon i Intel](https://github.com/DenysIvko/triki-dial/releases/latest/download/Triki-Dial-macOS.dmg) - otwórz plik DMG i przeciągnij Triki Dial do folderu Aplikacje.
- [Windows 10 od wersji 2004 i Windows 11, x64](https://github.com/DenysIvko/triki-dial/releases/latest/download/Triki-Dial-Windows-x64-Setup.exe) - uruchom instalator EXE.

Wydawca nie jest zweryfikowany. Porównaj sumę SHA-256 pobranego pliku z plikiem SHA256SUMS.txt na [stronie wydania](https://github.com/DenysIvko/triki-dial/releases/latest). Aplikacja nie wymaga konta.

## Jak połączyć Triki przez Bluetooth?

[Instrukcja instalacji Triki Dial](https://triki.kivdra.com/#setup) obejmuje macOS i Windows. Do połączenia potrzebujesz komputera z Bluetooth LE.

1. Zamknij Żappkę i inne aplikacje połączone z kontrolerem.
2. Włącz Bluetooth, uruchom Triki Dial i zezwól aplikacji na korzystanie z Bluetooth.
3. Naciśnij środek kapsla i poczekaj na połączenie. Triki Dial wyszukuje urządzenie bezpośrednio, więc nie musisz go parować na systemowej liście urządzeń Bluetooth.
4. Jeśli połączenie nie wraca po przerwie, wybierz Connect lub Reconnect w menu aplikacji. Domyślnie po 15 minutach bezczynności aplikacja rozłącza kontroler, żeby oszczędzać baterię.

## Jak sterować komputerem?

Przytrzymaj środek kapsla przez sekundę, puść i obróć kontroler. Kliknij raz, aby uruchomić wybraną akcję. Przytrzymaj ponownie przez sekundę, żeby zamknąć koło.

- **Volume** - obracaj w prawo, żeby zwiększyć głośność, lub w lewo, żeby zmniejszyć ją do zera. Kliknij, aby zakończyć. Domyślnie po czterech sekundach bezczynności regulator się zamknie.
- **Play/Pause** - wstrzymaj lub wznów odtwarzanie. Na Macu sterowanie odtwarzaniem i skróty klawiaturowe mogą wymagać uprawnienia Dostępność.
- **Edit wheel** - dodaj własne akcje i zmień ich kolejność. Na Macu możesz też uruchamiać skróty z aplikacji Skróty.

[Wypróbuj koło skrótów w przeglądarce](https://triki.kivdra.com/#demo). Działa bez kontrolera i nie zmienia głośności komputera.

## Prywatność i pomoc

Gesty i przypisane akcje pozostają na komputerze. Automatyczne sprawdzanie aktualizacji w serwisie GitHub można wyłączyć w ustawieniach aplikacji. Opcjonalna analityka strony internetowej nie odczytuje danych kontrolera.

- [Dokumentacja i kod źródłowy](https://github.com/DenysIvko/triki-dial)
- [Zgłoś problem](https://github.com/DenysIvko/triki-dial/issues)
