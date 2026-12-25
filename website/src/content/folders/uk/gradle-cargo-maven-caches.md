---
title: "Чи можна видалити ~/.gradle, ~/.cargo і ~/.m2? Що містить кожна"
description: Здебільшого так. Кеші завантажень Gradle, Cargo і Maven відбудовуються при наступній збірці, але ~/.cargo/bin містить встановлені вами інструменти. Ось що є кожною папкою.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: Кеші всередині них — так. Не ~/.cargo/bin і не конфігураційні файли, як-от ~/.m2/settings.xml чи init-скрипти Gradle.
comesBack: Залежності завантажуються знову при наступній збірці, тож перша збірка після цього повільна і потребує мережі.
lightmac: Очищення в застосунку бере кеші Gradle, Maven і Cargo, навіть нещодавно використані. Спільний CARGO_TARGET_DIR — завжди ваше рішення.
---

Здебільшого так. `~/.gradle`, `~/.cargo` і `~/.m2` кожна містить кеш завантажень, який інструмент збірки заповнює знову при наступній збірці. Кожна також містить щось, що не є кешем: папка `bin` у Cargo має програми, які ви встановили, а `settings.xml` у Maven і init-скрипти Gradle — це конфігурація. Видаляйте папки кешів, а не весь каталог.

## Що в ~/.gradle?

Це домашня папка користувача Gradle, і [документація Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) каже, що `GRADLE_USER_HOME` може її перемістити. Вона містить:

| Папка | Що це |
| --- | --- |
| `caches` | Завантажені залежності та інші кеші |
| `wrapper/dists` | Версії Gradle, завантажені оболонками проєктів |
| `jdks` | JDK, завантажені для ланцюжків інструментів |
| `daemon` | Реєстр демона і журнали |
| `init.d` | Ваші глобальні init-скрипти. Збережіть її. |
| `gradle.properties` | Ваші глобальні налаштування, часто з обліковими даними. Збережіть його. |

Gradle уже прибирає сам. За його документацією, невикористані випущені версії оболонок зберігаються 30 днів, а знімкові версії — 7, і кеш залежностей скидає артефакти, невикористані понад 30 днів. Прибирання запускається у фоні, коли демон зупиняється, щонайбільше раз на 24 години. Ви змінюєте збереження в init-скрипті під `init.d`, наприклад `cache-settings.init.gradle.kts`, із такими налаштуваннями, як `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, а `cleanup = Cleanup.DISABLED` його вимикає. Gradle каже, що кеш можна налаштовувати лише через init-скрипти. Після ручного очищення збірка із `--offline` падає, якщо модуль не кешований.

## Що в ~/.cargo?

[Домашня папка](https://doc.rust-lang.org/cargo/guide/cargo-home.html) Cargo містить:

| Папка | Що це |
| --- | --- |
| `bin` | Програми, встановлені командою `cargo install` або `rustup`. Не кеш. |
| `config.toml`, `credentials.toml` | Ваші налаштування Cargo і токени реєстрів. Збережіть їх. |
| `registry/index` | Метадані крейтів у реєстрі |
| `registry/cache` | Завантажені архіви `.crate` |
| `registry/src` | Ті архіви, розпаковані |
| `git/db`, `git/checkouts` | Залежності git |

Книга Cargo каже, що теоретично можна видалити будь-яку частину кешу, і Cargo відновить вихідні файли, розпакувавши архів, виконавши чекаут репозиторію або завантаживши знову. Cargo також очищується сам. Він відстежує використання глобального кешу і видаляє завантажені файли, не використані 3 місяці, і файли, які може згенерувати знову без мережі після 1 місяця. Ця перевірка запускається щонайбільше раз на день за замовчуванням, і `cache.auto-clean-frequency` (або `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) її змінює. Вона не запускається офлайн. Вивід збірки в папці `target` проєкту не відстежується: `cargo clean` його видаляє, а `cargo clean -n` показує, що це видалило б.

## Що в ~/.m2?

Локальний репозиторій Maven за замовчуванням — `~/.m2/repository`, як документує [`localRepository`](https://maven.apache.org/settings.html). Maven каже, що він кешує віддалені завантаження і тримає артефакти, які ви зібрали локально і не випустили. Його посібник каже, що вам не потрібно ним керувати, «хіба що очистити його, якщо бракує місця на диску». Заковика — у другій частині. Артефакт, який ви зібрали командою `mvn install` і ніколи не опублікували, існує лише там, тож дивіться, перш ніж видаляти папку. Поруч із ним `~/.m2/settings.xml` і `settings-security.xml` тримають ваші налаштування та зашифровані паролі; вони не є частиною репозиторію і повинні залишитися.

Для вужчого очищення ціль плагіна залежностей [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) видаляє залежності поточного проєкту з локального репозиторію:

```
mvn dependency:purge-local-repository -DreResolve=false
```

За замовчуванням вона повторно розв'язує їх після видалення, а `-DreResolve=false` це вимикає. Поза проєктом `-DmanualInclude=group:artifact` називає те, що видалити.

## Як перевірити розміри спочатку?

Ці команди лише читають:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Потім `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` показує частини, що можуть піти. Жодної з цих папок не існувало на Mac, який ми вимірювали, тож нам нічого назвати щодо розміру.

## Що LightMac робить із цими кешами

Очищення в застосунку бере `~/.gradle/caches`, `native`, `wrapper/dists` і `jdks`, `~/.m2/repository` у Maven і `wrapper/dists`, та `registry` у Cargo (cache, src, index) і `git`, навіть нещодавно використані. Команда `clm` чекає, доки вони не використовуватимуться 3 дні. Виняток — `~/.m2/repository` із вашими власними локальними збірками (див. нижче). Журнали демона Gradle, старші за 7 днів, рахуються сміттям. Спільний `CARGO_TARGET_DIR` між проєктами — завжди ваше рішення. Вона ніколи не чіпає `~/.cargo/bin`. Усе видалене потрапляє до Смітника, і Скасувати повертає його назад. Дивіться [Що LightMac очищує](/uk/safety/).

Невипущені локальні збірки Maven — єдина річ у цих папках, яку завантаження не може замінити. Якщо в `~/.m2/repository` є хоч щось, покладене туди `mvn install` чи `publishToMavenLocal`, LightMac відносить усю папку до перегляду й ніколи її не відмічає. Якщо там лише завантаження, вона обробляється як інші кеші. Пов'язано: [кеші npm, pnpm і Yarn](/uk/folders/npm-pnpm-yarn-caches/) і [кеш Homebrew](/uk/folders/homebrew-cache/). Очікування для кожного — у статті [Файли розробника на Mac: що можна видалити і що повертається](/uk/articles/what-developer-files-on-a-mac-come-back/).

## Джерела

- Gradle, [Каталог домашньої папки користувача Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) і [Кешування залежностей](https://docs.gradle.org/current/userguide/dependency_caching.html). Розкладка, збереження за замовчуванням, налаштування init-скриптів, `--offline`.
- Cargo, [Домашня папка Cargo](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Конфігурація: кеш](https://doc.rust-lang.org/cargo/reference/config.html) і [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Папки, вік автоприбирання і частота.
- Maven, [Вступ до репозиторіїв](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Налаштування](https://maven.apache.org/settings.html) і [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
