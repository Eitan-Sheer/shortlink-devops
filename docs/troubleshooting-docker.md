# Docker Troubleshooting Runbook — `shortlink` Stack

תיעוד 4 תרחישי שבירה ידנית שבוצעו על סטאק ה-Docker Compose (`app` + `db`), כולל הסימפטום, פקודות האבחון והפלטים האמיתיים שנצפו, שורש התקלה וצעדי השחזור.

---

## תרחיש 1: סיסמת `POSTGRES_PASSWORD` שגויה אחרי ש-`pgdata` כבר נוצר

- **השבירה:** שינוי `POSTGRES_PASSWORD` ב-`.env` (אחרי שה-volume `pgdata` כבר מאותחל) והרצת `docker compose up -d`.
- **הסימפטום:**
  ```text
  $ curl -sS --max-time 3 localhost:8000/readyz
  curl: (56) Recv failure: Connection reset by peer
  ```
  הקונטיינר `app` מתרסק בעלייה ונכנס ללולאת ריסטארט (`Up Less than a second (health: starting)`), ולכן גם `/healthz` לא עונה.
- **פקודות אבחון ופלט:**
  ```bash
  docker compose ps
  docker compose logs --tail 6 app
  docker compose logs --tail 4 db
  ```
  ```text
  shortlink-devops-app-1   shortlink:local      ...   Up Less than a second (health: starting)
  shortlink-devops-db-1    postgres:17-alpine   ...   Up 9 seconds (healthy)

  app-1 | sqlalchemy.exc.OperationalError: (psycopg.OperationalError) connection failed:
          connection to server at "172.18.0.2", port 5432 failed:
          FATAL:  password authentication failed for user "shortlink"
  app-1 | ERROR:    Application startup failed. Exiting.

  db-1  | FATAL:  password authentication failed for user "shortlink"
  db-1  | DETAIL: Connection matched file "/var/lib/postgresql/data/pg_hba.conf" line 128: "host all all all scram-sha-256"
  ```
- **שורש התקלה:** PostgreSQL קורא את `POSTGRES_PASSWORD` רק באתחול הראשון כשה-volume `pgdata` ריק. שינוי ב-`.env` אחר כך מעדכן את `DATABASE_URL` של `app`, אבל לא משנה את הסיסמה הקיימת בתוך ה-DB.
- **תיקון ואימות:** החזרת הסיסמה המקורית ל-`.env` והרצת `docker compose up -d --wait` (אין להשתמש ב-`down -v` בפרודקשן כי הוא מוחק את כל הנתונים). אימות: `curl -s localhost:8000/readyz` ← `{"status":"ready"}`.

---

## תרחיש 2: עצירת ה-DB (`docker compose stop db`) בזמן שהאפליקציה רצה

- **השבירה:** `docker compose stop db`.
- **הסימפטום:**
  ```text
  $ curl -si localhost:8000/readyz
  HTTP/1.1 503 Service Unavailable
  {"detail":"database unavailable"}

  $ curl -si localhost:8000/healthz
  HTTP/1.1 200 OK
  {"status":"ok"}
  ```
- **פקודת אבחון ופלט:**
  ```bash
  docker compose ps
  ```
  ```text
  NAME                     IMAGE             SERVICE   STATUS                   PORTS
  shortlink-devops-app-1   shortlink:local   app       Up 6 seconds (healthy)   0.0.0.0:8000->8000/tcp
  ```
- **שורש התקלה:** `app` נשאר `(healthy)` כי ה-`HEALTHCHECK` ב-Dockerfile בודק רק Liveness (`/healthz` — התהליך חי), בעוד ש-`/readyz` מבצע `SELECT 1` מול ה-DB ומחזיר `503`. בנוסף `docker compose ps` בלי `-a` מסתיר קונטיינרים עצורים כמו `db`.
- **תיקון ואימות:** `docker compose start db` ← `curl -s localhost:8000/readyz` מחזיר `{"status":"ready"}`.

---

## תרחיש 3: חוסר התאמת פורט (`"8000:80"` במקום `"8000:8000"`)

- **השבירה:** שינוי `ports` של `app` ב-`compose.yaml` ל-`"8000:80"` והרצת `docker compose up -d`.
- **הסימפטום:**
  ```text
  $ curl -sS localhost:8000/healthz
  curl: (56) Recv failure: Connection reset by peer
  ```
  אין קוד HTTP (ואין `502` כי אין Nginx בחזית) — TCP נסגר מיד ב-RST כי אף תהליך לא מאזין על פורט `80` בתוך הקונטיינר.
- **פקודות אבחון ופלט:**
  ```bash
  docker compose ps
  docker compose port app 80
  docker compose port app 8000
  ```
  ```text
  shortlink-devops-app-1 ... 8000/tcp, 0.0.0.0:8000->80/tcp, [::]:8000->80/tcp

  $ docker compose port app 80
  0.0.0.0:8000
  $ docker compose port app 8000
  :0
  ```
- **שורש התקלה:** Uvicorn מאזין בתוך הקונטיינר על פורט `8000`, אבל המיפוי העביר תעבורה מפורט `8000` ב-host לפורט `80` בקונטיינר.
- **תיקון ואימות:** החזרת `"8000:8000"` ב-`compose.yaml` והרצת `docker compose up -d --wait` ← `{"status":"ready"}`.

---

## תרחיש 4: הגבלת זיכרון (`mem_limit: 32m`) ו-OOMKill (Exit Code 137)

- **השבירה (חלק א' — עם `restart: "no"`):** הוספת `mem_limit: 32m` ו-`restart: "no"` תחת `app`, הרצת `docker compose up -d` ו-15 בקשות ל-`/readyz`.
- **אבחון ופלט (חלק א'):**
  ```bash
  docker compose ps -a app
  docker inspect --format 'OOMKilled={{.State.OOMKilled}} ExitCode={{.State.ExitCode}} Status={{.State.Status}}' shortlink-devops-app-1
  ```
  ```text
  NAME                     IMAGE             SERVICE   STATUS
  shortlink-devops-app-1   shortlink:local   app       Exited (137) 10 seconds ago

  OOMKilled=true ExitCode=137 Status=exited
  ```
- **אבחון ופלט (חלק ב' — עם `restart: unless-stopped`):**
  ```bash
  docker compose ps -a app
  docker inspect --format 'OOMKilled={{.State.OOMKilled}} RestartCount={{.RestartCount}} ExitCode={{.State.ExitCode}} Status={{.State.Status}}' shortlink-devops-app-1
  docker events --since 2m --until 0s --filter event=oom
  ```
  ```text
  shortlink-devops-app-1   shortlink:local   app       Restarting (137) Less than a second ago
  OOMKilled=true RestartCount=3 ExitCode=137 Status=restarting

  2026-12-28T11:55:07... container oom 1ae33777... (name=shortlink-devops-app-1)
  2026-12-28T11:55:22... container oom aeee7d1b... (name=shortlink-devops-app-1)
  2026-12-28T11:55:24... container oom aeee7d1b... (name=shortlink-devops-app-1)
  ```
- **שורש התקלה:** האפליקציה צורכת ~`83MiB` RAM, וכשהיא חוצה את מגבלת ה-cgroup (`32m`) ה-OOM killer של הקרנל הורג אותה מיידית עם `SIGKILL` (`128 + 9 = 137`) בלי הודעת שגיאה באפליקציה. עם `restart: unless-stopped` הקונטיינר נכנס ללולאת ריסטארט (ו-`OOMKilled` משקף רק את הריצה האחרונה ולכן ברגע עלייה עשוי להיראות `false`), ולכן `docker events --filter event=oom` הוא הראיה ההיסטורית המדויקת.
- **תיקון ואימות:** הסרת `mem_limit: 32m` והחזרת `restart: unless-stopped` ב-`compose.yaml`, והרצת `docker compose up -d --wait` ← `{"status":"ready"}`.
