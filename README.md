# HyperGrid deploy (GitHub Action)

Wysyła bota na serwer [HyperGrid](https://hypergrid.pl) przy każdym `git push`: tylko zmienione pliki,
ze sprawdzeniem sum kontrolnych na serwerze, potem restart. Pod spodem to `hg deploy` z HyperGrid CLI.

## Start w 3 krokach

1. W panelu: **CLI (terminal) → Wdrażanie z GitHuba → Utwórz token dla GitHuba**. Token działa tylko na
   wybranym serwerze i tylko do wdrażania.
2. W repozytorium: **Settings → Secrets and variables → Actions → New repository secret**,
   nazwa `HYPERGRID_TOKEN`, wartość: token.
3. Plik `.github/workflows/hypergrid.yml`:

```yaml
name: Wdrożenie na HyperGrid
on:
  push:
    branches: [main]
permissions:
  contents: read
concurrency: hypergrid   # kolejny push czeka, aż skończy się poprzednie wdrożenie
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: HyperGridCloud/deploy@v1
        with:
          token: ${{ secrets.HYPERGRID_TOKEN }}
          server: ID-TWOJEGO-SERWERA   # można pominąć
```

## Opcje

| Opcja | Domyślnie | Co robi |
| --- | --- | --- |
| `token` | (wymagane) | token CI z panelu |
| `server` | z tokenu / `hypergrid.json` | ID serwera |
| `path` | `.` | folder bota w repozytorium |
| `delete` | `false` | usuwa z serwera pliki, których nie ma w repozytorium (dane bota i `.env` zostają) |
| `restart` | `true` | restart po wdrożeniu |
| `message` | skrót i tytuł commita | opis w historii wdrożeń |
| `version` | `latest` | wersja CLI |

Wyniki: `deployment` (ID wdrożenia) i `files` (liczba wysłanych plików). Podsumowanie trafia do zakładki
Summary przebiegu.

## Co jest wysyłane

Wszystko z folderu poza `node_modules`, `.git`, `.venv` i plikami z `.gitignore`. Dane bota na serwerze
(`data/**`, bazy `*.db`/`*.sqlite`, `logs/**`) nie są nadpisywane. Zależności instaluje serwer przy starcie.
Reguły można zmienić w `hypergrid.json` (`ignore`, `keep`), tak jak dla `hg deploy`.

## Bezpieczeństwo

- Token CI może tylko: zobaczyć swój serwer, wdrożyć pliki, zrestartować bota i cofnąć wdrożenie.
  Nie ma dostępu do konsoli, przeglądania plików, kopii zapasowych, innych serwerów ani konta.
- Każde wdrożenie jest w historii (`hg deploys`) i w aktywności serwera w panelu; `hg rollback` cofa je.
- Token odwołasz w panelu jednym kliknięciem. Nieużywany przez 180 dni wygasa sam.

## Cofnięcie wdrożenia

W terminalu: `hg rollback`. Kolejne wywołania cofają dalej (do 5 wdrożeń wstecz).

## Kody błędów

`2` brak plików bota w folderze (sprawdź `path`) · `3` token nieważny/odwołany · `4` brak dostępu · `5` trwa inne wdrożenie albo serwer nie jest gotowy.
