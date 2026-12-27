# Linux Troubleshooting Runbook — `shortlink` Stack

מסמך זה מתעד 5 תרחישי תקלה (שבירה מכוונת) שבוצעו על סביבת הייצור המקומית (`Nginx` + `systemd/Uvicorn` + `PostgreSQL`), כולל כלי האבחון (`systemctl`, `journalctl`, `ss`, `curl`, `df`), הפלטים שנצפו, שורש התקלה וצעדי השחזור.

---

## תרחיש 1: הריגת תהליך האפליקציה בפתאומיות (`SIGKILL`)

בדיקת מנגנון ההתאוששות האוטומטית (Self-Healing) של `systemd` כאשר תהליך ה-Uvicorn מתרסק ללא אפשרות לביצוע כיבוי מסודר.

- **מה בוצע (שבירה):**
  ```bash
  OLD_PID="$(systemctl show -p MainPID --value shortlink)" # PID 450
  sudo kill -9 "$OLD_PID"
  ```
- **תסמינים שנצפו:**
  - **`curl -si http://localhost/readyz` (מיד לאחר ההריגה):** החזיר `HTTP/1.1 502 Bad Gateway` מ-Nginx.
  - **`ss -tlnp | grep 8000`:** פלט ריק — אף תהליך לא מאזין על פורט `8000` במהלך חלון ההמתנה.
  - **`journalctl -u shortlink`:**
    ```text
    Dec 27 11:21:15 ... systemd[1]: shortlink.service: Main process exited, code=killed, status=9/KILL
    Dec 27 11:21:15 ... systemd[1]: shortlink.service: Failed with result 'signal'.
    Dec 27 11:21:18 ... systemd[1]: shortlink.service: Scheduled restart job, restart counter is at 1.
    Dec 27 11:21:18 ... systemd[1]: Started shortlink.service - shortlink API.
    Dec 27 11:21:19 ... uvicorn[47633]: INFO: Uvicorn running on http://127.0.0.1:8000
    ```
- **שורש התקלה (Root Cause):** התהליך נהרג מיידית ע"י אות `9/KILL`. בזכות ההגדרות `Restart=on-failure` ו-`RestartSec=3` בקובץ ה-Unit, `systemd` זיהה את הכשל והרים תהליך חדש (`PID 47633`) כעבור 3 שניות בדיוק.
- **תיקון ואימות:** התאוששות אוטומטית מלאה. כעבור 4 שניות `curl -si http://localhost/readyz` חזר להחזיר `HTTP/1.1 200 OK`.

---

## תרחיש 2: סיסמת מסד נתונים שגויה ב-`/etc/shortlink/shortlink.env`

סימולציה של אי-התאמה בסיסמת ה-PostgreSQL בין מסד הנתונים לבין קובץ הסביבה של השירות.

- **מה בוצע (שבירה):**
  ```bash
  sudo sed -i 's|shortlink:[^@]*@|shortlink:WRONGPASS@|' /etc/shortlink/shortlink.env
  sudo systemctl restart shortlink
  ```
- **תסמינים שנצפו:**
  - **`systemctl status shortlink`:** השירות תקוע בלולאת הפעלה מחדש: `Active: activating (auto-restart) (Result: exit-code)`, `status=3`.
  - **`ss -tlnp | grep 8000`:** פלט ריק (האפליקציה קורסת עוד לפני שהיא מאזינה על הפורט).
  - **`curl -si http://localhost/readyz`:** החזיר `HTTP/1.1 502 Bad Gateway` (מ-Nginx).
  - **`journalctl -u shortlink`:**
    ```text
    sqlalchemy.exc.OperationalError: (psycopg.OperationalError) connection failed:
    connection to server at "127.0.0.1", port 5432 failed:
    FATAL: password authentication failed for user "shortlink"
    ERROR: Application startup failed. Exiting.
    ```
- **שורש התקלה (Root Cause):** האפליקציה מאמתת חיבור ל-PostgreSQL כבר בשלב העלייה (Startup). עקב סיסמה שגויה, `psycopg` דוחה את החיבור, Uvicorn יוצא עם קוד שגיאה `3`, ו-Nginx מחזיר `502` כי אין תהליך שמאזין על פורט `8000`.
- **תיקון ואימות:**
  ```bash
  sudo cp -p /tmp/shortlink.env.bak /etc/shortlink/shortlink.env
  sudo systemctl restart shortlink
  curl -i http://localhost/readyz  # HTTP/1.1 200 OK
  ```

---

## תרחיש 3: חוסר התאמת פורטים (Uvicorn על `8001`, Nginx מפנה ל-`8000`)

תקלת קונפיגורציה קלאסית שבה שני השירותים מדווחים `active`, אך המשתמשים מקבלים שגיאה.

- **מה בוצע (שבירה):**
  שינוי `--port 8000` ל-`--port 8001` ב-`/etc/systemd/system/shortlink.service`, טעינת `daemon-reload` והפעלה מחדש של `shortlink`.
- **תסמינים שנצפו:**
  - **`systemctl is-active shortlink nginx`:** שני השירותים מדווחים `active`.
  - **`ss -tlnp | grep -E '8000|8001|:80 '`:** `nginx` מאזין על `0.0.0.0:80`, ואין מאזין על `127.0.0.1:8000`.
  - **`curl -si http://localhost/readyz`:** החזיר `HTTP/1.1 502 Bad Gateway`.
  - **`/var/log/nginx/error.log`:**
    ```text
    [error] connect() failed (111: Connection refused) while connecting to upstream,
    client: 127.0.0.1, server: _, request: "GET /readyz HTTP/1.1",
    upstream: "http://127.0.0.1:8000/readyz", host: "localhost"
    ```
- **שורש התקלה (Root Cause):** Nginx ממשיך להעביר בקשות ל-`http://127.0.0.1:8000` בעוד האפליקציה הועברה לפורט אחר, ולכן הקרנל מחזיר `Connection refused`.
- **תיקון ואימות:**
  ```bash
  sudo cp -p /tmp/shortlink.service.bak /etc/systemd/system/shortlink.service
  sudo systemctl daemon-reload
  sudo systemctl restart shortlink
  curl -i http://localhost/readyz  # HTTP/1.1 200 OK | {"status":"ready"}
  ```

---

## תרחיש 4: הרשאות קבצים (`chmod 600` על `shortlink.env` ועל קוד האפליקציה)

בדיקת ההשפעה של שלילת הרשאות קריאה ממשתמש השירות `shortlink`.

- **מה בוצע (שבירה):**
  1. `sudo chmod 600 /etc/shortlink/shortlink.env` (הרשאות `-rw------- 1 root shortlink`).
  2. `sudo chmod 600 /opt/shortlink/src/app/main.py` ו-`sudo chown root:root /opt/shortlink/src/app/main.py`.
- **תסמינים שנצפו:**
  - **על `shortlink.env`:** `systemctl is-active shortlink` המשיך להציג `active` (מכיוון ש-`systemd` קורא את `EnvironmentFile=` כ-`root` לפני הורדת ההרשאות), אך ניסיון גישה ישיר כמשתמש השירות (`sudo -u shortlink cat /etc/shortlink/shortlink.env`) נכשל עם `Permission denied`.
  - **על `app/main.py`:** לאחר הפעלה מחדש, `curl -si http://localhost/readyz` החזיר `HTTP/1.1 502 Bad Gateway` מכיוון שמשתמש `shortlink` לא יכול לקרוא את קובץ הקוד הראשי.
- **שורש התקלה (Root Cause):** הפרדת ההרשאות של לינוקס חוסמת את המשתמש `shortlink` מלקרוא קבצים בבעלות `root` עם הרשאות `600`. עבור `shortlink.env` ההרשאה הנדרשת היא `640` (`root:shortlink`) כדי לאפשר קריאה לקבוצה בלבד.
- **תיקון ואימות:**
  ```bash
  sudo chmod 640 /etc/shortlink/shortlink.env
  sudo chown shortlink:shortlink /opt/shortlink/src/app/main.py
  sudo chmod 644 /opt/shortlink/src/app/main.py
  sudo systemctl restart shortlink
  curl -s http://localhost/readyz  # {"status":"ready"}
  ```

---

## תרחיש 5: מילוי שטח דיסק (`fallocate` וסימולציית `ENOSPC`)

בדיקת ניטור שטח הדיסק ב-`status.sh` וסימולציה בטוחה של שגיאת דיסק מלא (100% ניצול).

- **מה בוצע (שבירה):**
  1. הקצאת קובץ של 2GB ב-`/opt/shortlink`: `sudo fallocate -l 2G /opt/shortlink/big.bin`.
  2. סימולציה בטוחה של דיסק מלא ב-100% על מחיצת `tmpfs` זמנית בגודל 10MB (`/mnt/tiny-disk`).
- **תסמינים שנצפו:**
  - **`sudo ./scripts/status.sh`:** הראה קפיצה מיידית בניצול של `/opt` מ-`197M` ל-`2.2G` (`fs=1% used (951G avail on /)`).
  - **`df -h /mnt/tiny-disk`:** הציג `Size 10M, Used 10M, Avail 0, Use% 100%`.
  - **ניסיון כתיבה (`echo "test" | sudo tee /mnt/tiny-disk/new.txt`):** נכשל עם:
    ```text
    /mnt/tiny-disk/new.txt: No space left on device (os error 28)
    ```
- **שורש התקלה (Root Cause):** כאשר מערכת הקבצים מגיעה ל-100% ניצול (`ENOSPC` / `os error 28`), הקרנל חוסם כל כתיבה חדשה — במצב כזה בשרת ייצור, PostgreSQL לא יוכל לכתוב ל-WAL וכל בקשות ה-`POST` ייכשלו.
- **תיקון ואימות:**
  ```bash
  sudo rm -f /opt/shortlink/big.bin
  sudo umount /mnt/tiny-disk && sudo rmdir /mnt/tiny-disk
  sudo rm -f /tmp/shortlink.env.bak /tmp/shortlink.service.bak
  ```