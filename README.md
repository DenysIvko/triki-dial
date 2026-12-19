# Triki Dial

Zamień kontroler Triki z Żabki w pilota Bluetooth do komputera. Przytrzymaj przycisk przez **jedną sekundę**, puść, obróć kapsel i kliknij. Podświetlenie przesuwa się zgodnie z kierunkiem obrotu. Aby zamknąć koło, ponownie przytrzymaj przycisk, odwróć kapsel lub odczekaj 18 sekund.

[Pobierz aplikację](https://github.com/DenysIvko/triki-dial/releases/latest) · [Wypróbuj koło](https://triki.kivdra.com/#demo)

![Edytor koła na Macu z przykładowymi odczytami](Docs/settings.png)

## Instalacja

- **macOS 14 lub nowszy** - otwórz Triki-Dial-macOS.dmg, przeciągnij Triki Dial do folderu Aplikacje, wysuń obraz dysku i uruchom zainstalowaną aplikację. Zezwól na dostęp do Bluetooth. Jeśli skróty klawiszowe lub sterowanie muzyką nie działają, zezwól aplikacji na dostęp w Ustawieniach systemowych > Prywatność i ochrona > Dostępność.
- **Windows 10 od wersji 2004 lub Windows 11, x64** - uruchom Triki-Dial-Windows-x64-Setup.exe. Instalator zawiera .NET i instaluje aplikację dla bieżącego użytkownika. Jeśli pojawi się monit, zezwól na dostęp do Bluetooth.
- Wydawca nie jest zweryfikowany. Gatekeeper lub SmartScreen może wyświetlić ostrzeżenie. Wersja na Maca ma podpis lokalny i nie przeszła procesu notaryzacji Apple. Przed instalacją porównaj sumę kontrolną pliku z wartością w SHA256SUMS.txt.
- Zamknij Żappkę i inne aplikacje połączone z kontrolerem. Naciśnij przycisk raz i poczekaj na połączenie. Aplikacja zapamięta pierwszy kontroler Triki, który wyśle poprawne dane. Wybierz **Zapomnij**, aby zmienić urządzenie.
- Po zamknięciu okna aplikacja nadal działa. W menu Triki na Macu wybierz **Edytuj koło**. W Windows kliknij dwukrotnie ikonę w zasobniku systemowym. Uruchamianie po zalogowaniu jest domyślnie włączone. Możesz to zmienić w ustawieniach.

## Własne skróty

Wybierz **Dodaj akcję**, wpisz nazwę i wskaż cel. Po zapisaniu użyj strzałek, żeby zmienić kolejność. Obróć koło za ósmą pozycję, aby przejść do następnej strony. Usunięcie akcji nie usuwa pliku z dysku.

| Akcja | Jak działa |
| --- | --- |
| Głośność | Kliknij i obróć w prawo, żeby podgłośnić, albo w lewo, żeby ściszyć. Koło zatrzymuje się na 0% i 100%. Kliknij ponownie lub odczekaj cztery sekundy. Czas i krok regulacji możesz zmienić w ustawieniach. Niektóre urządzenia audio wymagają użycia własnego regulatora. |
| Odtwórz/pauza | Włącza lub wstrzymuje odtwarzanie multimediów. |
| Aplikacja lub plik | Otwiera program, dokument lub folder. |
| Strona internetowa | Otwiera adres HTTP lub HTTPS w domyślnej przeglądarce. |
| Skrót klawiszowy | Nagraj kombinację klawiszy. Przed otwarciem koła przejdź do aplikacji, która ma odebrać skrót. Zmiana aktywnego okna podczas wybierania anuluje wysłanie skrótu. |
| Skrót Apple | Uruchamia na Macu zadanie o podanej nazwie. Przetestuj je w aplikacji Skróty, aby wcześniej zatwierdzić wymagane uprawnienia. |

Przy domyślnym kroku 2% pełny obrót odpowiada całemu zakresowi głośności. Pierścień zaczyna się na górze i pokazuje aktualny poziom dźwięku.

<img src="Docs/volume.png" alt="Koło głośności wypełnione w 42%" width="360">

W zakładce **Gesty** ustaw czas przytrzymania, czułość i kierunek obrotu oraz anulowanie przez odwrócenie kontrolera. Podwójne i mocne kliknięcie mogą uruchamiać akcje bez otwierania koła. Domyślnie są wyłączone. Przycisk wykrywa tylko naciśnięcie i zwolnienie. Aplikacja szacuje siłę kliknięcia na podstawie skoku przyspieszenia, więc ruch ręki też wpływa na odczyt. Wybierz akcje, które łatwo cofnąć.

Po 15 minutach bezczynności aplikacja domyślnie zwalnia połączenie Bluetooth. Przez kilka minut kontroler może jeszcze nadawać. Wybierz **Połącz ponownie** lub naciśnij przycisk, aby obudzić uśpione urządzenie. Poziom baterii na Macu to przybliżony odczyt z chwili połączenia.

## Aktualizacje i prywatność

Ustawienia i identyfikator kontrolera pozostają na komputerze. Raz dziennie aplikacja sprawdza najnowszą stabilną wersję w publicznym API GitHub Releases. Nie wysyła przy tym skrótów ani danych z czujników. W ustawieniach możesz wyłączyć codzienne sprawdzanie i sprawdzać aktualizacje ręcznie.

Pobierz nową wersję, zamknij aplikację i zastąp jej kopię na Macu lub ponownie uruchom instalator w Windows. Ustawienia zostaną zachowane. Aplikacja nie instaluje aktualizacji automatycznie.

## Kompilacja

- Mac z Xcode i Swift - uruchom `./test.sh`, `./build.sh install` i `open "$HOME/Applications/Triki Dial.app"`. Przed kolejną kompilacją zamknij aplikację. Skrypt `./package-mac.sh` tworzy uniwersalny obraz DMG. Skrypt `./render.sh` zapisuje podglądy interfejsu. Skrypt `./launch-test.sh` otwiera Kalkulator i zamyka go, jeśli sam go uruchomił.
- Windows z .NET 10 - uruchom `dotnet build Windows`, a następnie `dotnet run --project Windows -- --self-test`. Proces kompilacji w GitHub Actions pakuje program i środowisko uruchomieniowe za pomocą Inno Setup 6, instaluje aplikację, testuje ją i usuwa.
- Przed wydaniem zmień VERSION i Docs/Release.md. GitHub Actions testuje obie platformy w każdym PR. Po udanej kompilacji na gałęzi main publikuje instalatory i sumy SHA-256, a następnie wdraża katalog Site w GitHub Pages.

Wersja na Maca korzysta z CoreBluetooth i Core Audio. Wersja na Windows używa Windows GATT i NAudio. Obie odczytują dane z częstotliwością 52 Hz, eliminują drgania styków i wyznaczają obrót wokół kierunku grawitacji. Dzięki temu kontroler działa po obu stronach. Aplikacja pomija obrót przy wciśniętym przycisku i odrzuca przerwane gesty. Zmiany oprogramowania kontrolera nie są potrzebne.

To niezależny projekt. Dokumentację kontrolera i protokołu znajdziesz na stronach [Żabki](https://triki.zabka.pl/), [ha-triki](https://github.com/elenium3/ha-triki/blob/main/docs/protocol.md), [Flopsstuff](https://flopsstuff.github.io/triki/guide/ble-protocol), [TrikiScope](https://github.com/Maku-hub/TrikiScope) i [TRIKI Control](https://github.com/koksny/TRIKI-Control/blob/main/docs/protocol.md).
