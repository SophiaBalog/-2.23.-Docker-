# Learniva — Django + MySQL у Docker

Learniva — навчальна платформа на Django: курси, уроки, тести та результати
учнів. Цей репозиторій містить контейнеризовану версію проєкту звіту з
практики: застосунок і MySQL піднімаються однією командою, усі налаштування
читаються зі змінних середовища, дані бази зберігаються у volume.

## Стек

- Python 3.13, Django 5.2
- MySQL 8.4 (`mysqlclient`)
- WhiteNoise для статики; Gunicorn у продакшн-варіанті (`compose.prod.yml`)
- Docker Compose

## Швидкий старт

Потрібен лише [Docker Desktop](https://www.docker.com/products/docker-desktop/)
(або Docker Engine + Compose v2). Python і MySQL на хості не потрібні.

```bash
cp .env.example .env
docker compose up --build
```

У PowerShell замініть першу команду на `Copy-Item .env.example .env`.

Після цього відкрийте <http://localhost:8000>.

Під час першого старту контейнер `web` сам застосовує міграції та збирає
статику (`entrypoint.sh`), а MySQL створює базу й користувача зі змінних
`DB_NAME`, `DB_USER`, `DB_PASSWORD` з `.env`. Нічого вручну запускати не
потрібно.

## Сервіси

| Сервіс | Образ / збірка | Порт | Де лежать дані |
| --- | --- | --- | --- |
| `web` | збірка з `Dockerfile` → `learniva-web:dev` | `8000:8000` | тимчасові файли в контейнері (`/app/staticfiles`) |
| `db` | `mysql:8.4` | не публікується назовні, доступний у мережі Compose як `db:3306` | named volume `learniva_mysql_data` → `/var/lib/mysql` |

Сервіс `web` чекає на базу через `depends_on` з `condition: service_healthy`.
Сам `depends_on` без healthcheck гарантує лише те, що контейнер бази
_запущено_, а не те, що MySQL уже приймає підключення.

## Змінні середовища

Усі значення задаються у `.env` (шаблон — `.env.example`). Справжній `.env`
не комітиться і не потрапляє в образ.

| Змінна | Приклад | Призначення |
| --- | --- | --- |
| `DJANGO_SECRET_KEY` | випадковий рядок | підпис сесій і CSRF; обов'язкова |
| `DJANGO_DEBUG` | `1` | `1` — режим розробки, будь-яке інше значення або відсутність — `DEBUG=False` |
| `DJANGO_ALLOWED_HOSTS` | `localhost,127.0.0.1` | список хостів через кому |
| `DB_NAME` | `learniva_db` | ім'я бази |
| `DB_USER` | `learniva` | користувач Django у MySQL |
| `DB_PASSWORD` | `learniva_db_password` | його пароль |
| `DB_HOST` | `db` | **ім'я сервісу Compose**, а не `localhost` |
| `DB_PORT` | `3306` | порт MySQL |
| `MYSQL_ROOT_PASSWORD` | `learniva_root_password` | root-пароль MySQL; його ж використовує healthcheck |
| `GOOGLE_OAUTH2_KEY`, `GOOGLE_OAUTH2_SECRET` | порожні | необов'язковий вхід через Google |

Щоб згенерувати справжній ключ для `.env`:

```bash
python -c "import secrets; print(secrets.token_urlsafe(50))"
```

## Зупинка, перезапуск і дані

```bash
docker compose down          # прибирає контейнери та мережу, volume лишається
docker compose up -d         # дані на місці
docker compose down -v       # ПЛЮС видаляє volume -> усі дані бази втрачено
```

Дані живуть у named volume `learniva_mysql_data`, тому `down` і навіть
видалення образу їх не чіпають. `down -v` видаляє і сам volume — після
нього база створюється з нуля, міграції застосовуються заново й усі курси,
користувачі та результати тестів зникають.

## Робота з контейнером

```bash
docker compose exec web bash          # shell у контейнері застосунку
docker compose exec web python manage.py createsuperuser
docker compose exec web python manage.py shell
docker compose exec db mysql -u root -p learniva_db   # пароль — з .env
```

Логи:

```bash
docker compose logs -f web    # запити runserver, міграції, помилки
docker compose logs -f db     # запуск MySQL
docker compose ps             # стан контейнерів і healthcheck
```

Після зміни коду потрібно перезібрати образ (bind mount навмисно не
використовується): `docker compose up -d --build`.

## Продакшн-варіант (необов'язково)

```bash
docker compose -f compose.yml -f compose.prod.yml up -d --build
```

Тут замість `runserver` працює Gunicorn (3 воркери), а `DEBUG` примусово
вимкнений. Статику збирає `entrypoint.sh`, віддає WhiteNoise — окремий
nginx для цього демо не потрібен. Повернутися до режиму розробки:
`docker compose up -d --force-recreate`.

## Перевірка «з чистої машини»

```bash
git clone https://github.com/SophiaBalog/-2.23.-Docker-.git
cd ./-2.23.-Docker-
cp .env.example .env
docker compose down -v
docker compose up --build
```

Після запуску:

```text
$ docker compose ps
NAME             IMAGE              COMMAND                  SERVICE   CREATED         STATUS                   PORTS
learniva-db-1    mysql:8.4          "docker-entrypoint.s…"   db        19 seconds ago  Up 18 seconds (healthy)  3306/tcp, 33060/tcp
learniva-web-1   learniva-web:dev   "sh /app/entrypoint.…"   web       19 seconds ago  Up 8 seconds            0.0.0.0:8000->8000/tcp, [::]:8000->8000/tcp
```

![Застосунок Learniva на localhost:8000](docs/learniva-app.jpg)

Перевірка, що `.env` не потрапив в образ (запускати без bind mount):

```bash
docker run --rm learniva-web:dev ls -a /app
# у виводі є .env.example, але немає .env, .git і .venv
```

## Перенесення даних зі старої бази

Дані з попередньої бази самі не переїжджають. Ще до переходу на Docker
(наприклад, на SQLite) зробіть фікстуру:

```bash
python manage.py dumpdata --exclude contenttypes --exclude auth.permission > data.json
```

Після першого `migrate` у контейнері завантажте її:

```bash
docker compose exec web python manage.py loaddata data.json
```

## Що змінилося порівняно із запуском без Docker

- `settings.py` більше не містить паролів, адрес бази й `DEBUG=True`:
  `SECRET_KEY`, `DEBUG`, `ALLOWED_HOSTS` і параметри MySQL читаються з
  `os.environ`, а значення приходять із `.env` під час запуску. Раніше
  пароль бази був запасним значенням прямо в коді — тепер без змінних
  середовища застосунок навмисно не стартує.
- `PyMySQL` замінено на звичайний `mysqlclient`: драйвер збирається в
  окремій стадії `builder`, а в підсумковому образі немає компілятора.
- Міграції й `collectstatic` винесені зі збірки образу в `entrypoint.sh`,
  бо на момент збірки бази ще не існує.
- Додано запуск від непривілейованого користувача `appuser`, healthcheck
  для MySQL і named volume для даних.

## Якщо щось не працює

- **`Bind for 0.0.0.0:8000 failed: port is already allocated`** — порт
  зайнятий іншим проєктом. Зупиніть його або змініть лівий порт у
  `compose.yml` (наприклад, `"8001:8000"`).
- **`Can't connect to MySQL server`** — перевірте, що `DB_HOST=db`, а не
  `localhost`: у контейнері `localhost` — це сам контейнер `web`.
- **Адмінка без стилів** — це очікувано, якщо `DJANGO_DEBUG=0` і не було
  `collectstatic`; у цьому проєкті статику збирає `entrypoint.sh`, тому
  сторінки оформлені за будь-якого значення `DEBUG`.
- **`Environment variable ... is not set`** — скопіюйте `.env.example` у
  `.env` і перезапустіть Compose.

## Короткі відповіді для самоперевірки

1. **Змінили `views.py`.** Першою перебудується інструкція `COPY . .`, бо
   саме її вхідні дані змінилися. `COPY requirements.txt` і
   `RUN pip install` лежать вище й беруться з кешу — залежності не
   перевстановлюються.
2. **`"HOST": "localhost"`.** У контейнері `localhost` — це сам контейнер
   `web`, де MySQL немає. Потрібне ім'я сервісу `db`.
3. **`down` vs `down -v`.** `down` видаляє контейнери й мережу, але named
   volume з `/var/lib/mysql` лишається. `down -v` видаляє ще й volume,
   тому дані зникають.
4. **`depends_on: [db]` без healthcheck.** Compose лише запускає `db` і
   одразу запускає `web`; Django може звернутися до MySQL під час
   ініціалізації бази й отримати `Connection refused`. `service_healthy`
   чекає, поки healthcheck почне проходити.
5. **Секрет у `ENV` Dockerfile.** Після видалення рядка й перезбірки ключ
   все одно лишається у старому образі та в його шарах (`docker history`,
   `docker inspect`). Такий ключ треба вважати скомпрометованим і
   замінити; саме тому секрети передаються лише під час запуску.
