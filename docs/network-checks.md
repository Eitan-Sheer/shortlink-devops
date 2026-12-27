# Network Layer Checks — `shortlink` Stack

תיעוד בדיקות הרשת שכבה אחר שכבה מול השירות המקומי (`Nginx :80` -> `Uvicorn :8000` -> `PostgreSQL :5432`) בסביבת Ubuntu 24.04 על WSL2.

## TCP

```bash
curl -v localhost/healthz
```

```text
* Host localhost:80 was resolved.
* IPv6: ::1
* IPv4: 127.0.0.1
*   Trying [::1]:80...
* connect to ::1 port 80 from ::1 port 41912 failed: Connection refused
*   Trying 127.0.0.1:80...
* Established connection to localhost (127.0.0.1 port 80) from 127.0.0.1 port 60816
> GET /healthz HTTP/1.1
> Host: localhost
< HTTP/1.1 200 OK
< Server: nginx/1.28.3 (Ubuntu)
{"status":"ok"}
```

**מה הפלט מראה:** `localhost` נפתר תחילה ל-`::1` (IPv6), אך מכיוון ש-Nginx מאזין על IPv4 בלבד החיבור נדחה (`Connection refused`) ו-`curl` מבצע fallback מיידי ל-`127.0.0.1:80` ומשלים TCP handshake ו-HTTP 200.

## HTTP

```bash
CODE=$(curl -s -X POST localhost/links -H 'Content-Type: application/json' \
  -d '{"url":"https://entry-point.me/"}' | jq -r .code)
curl -si "localhost/$CODE" | grep -iE '^(HTTP|location)'
```

```text
CODE=uAnrNzX
HTTP/1.1 302 Found
location: https://entry-point.me/
```

**מה הפלט מראה:** יצירת הקישור נשמרת ב-PostgreSQL דרך Nginx -> FastAPI, ובקשת `GET` לקוד הקצר מחזירה הפניה זמנית (`302 Found`) עם כותרת `location` לכתובת היעד.

## DNS

```bash
resolvectl status | head -20
dig entry-point.me
dig +trace @1.1.1.1 entry-point.me | tail -15
```

```text
  resolv.conf mode: foreign
Current DNS Server: 10.255.255.254

;; ANSWER SECTION:
entry-point.me.         60      IN      A       92.113.23.123
entry-point.me.         60      IN      A       92.113.16.85
;; SERVER: 10.255.255.254#53(10.255.255.254) (UDP)

entry-point.me.         3600    IN      NS      ns2.dns-parking.com.
entry-point.me.         3600    IN      NS      ns1.dns-parking.com.
;; Received 577 bytes from 199.253.59.1#53(a0.nic.me) in 307 ms
entry-point.me.         60      IN      A       92.113.23.220
entry-point.me.         60      IN      A       92.113.16.193
;; Received 75 bytes from 162.159.25.42#53(ns2.dns-parking.com) in 271 ms
```

**מה הפלט מראה:** ב-WSL2 ה-resolver המקומי (`10.255.255.254`) שייך ל-Windows ואינו מאפשר שאילתות איטרטיביות של `dig +trace`; עקיפה דרך `@1.1.1.1` מציגה את שרשרת ההאצלה המלאה משרת ה-TLD (`a0.nic.me`) אל השרת הסמכותי (`ns2.dns-parking.com`) ועד לרשומות ה-`A`.

## Packets

```bash
sudo tcpdump -i lo port 8000 -nn -c 10
# במקביל: curl -s localhost:8000/healthz
```

```text
19:56:30.720069 IP6 ::1.45228 > ::1.8000: Flags [S], seq 1571395063, ..., length 0
19:56:30.720075 IP6 ::1.8000 > ::1.45228: Flags [R.], seq 0, ack 1571395064, win 0, length 0
19:56:30.720126 IP 127.0.0.1.45370 > 127.0.0.1.8000: Flags [S], seq 328980401, ..., length 0
19:56:30.720144 IP 127.0.0.1.8000 > 127.0.0.1.45370: Flags [S.], seq 3564335250, ack 328980402, ..., length 0
19:56:30.720153 IP 127.0.0.1.45370 > 127.0.0.1.8000: Flags [.], ack 1, ..., length 0
19:56:30.720198 IP 127.0.0.1.45370 > 127.0.0.1.8000: Flags [P.], seq 1:86, ack 1, ..., length 85
19:56:30.721606 IP 127.0.0.1.8000 > 127.0.0.1.45370: Flags [P.], seq 1:126, ack 86, ..., length 125
19:56:30.721667 IP 127.0.0.1.8000 > 127.0.0.1.45370: Flags [P.], seq 126:141, ack 86, ..., length 15
10 packets captured
```

**מה הפלט מראה:** ברמת הפאקטים רואים דחיית IPv6 (`[S]` -> `[R.]` Reset), ואחריה 3-way handshake מלא על IPv4 (`[S]` SYN, `[S.]` SYN/ACK, `[.]` ACK), שליחת בקשת ה-HTTP (`length 85`), והחזרת הכותרות (`125`) וגוף ה-JSON (`15` בתים — `{"status":"ok"}`).

## Firewall

```bash
sudo ufw allow 22/tcp && sudo ufw allow 80/tcp && sudo ufw status
```

```text
Rules updated
Rules updated (v6)
Rules updated
Rules updated (v6)
Status: inactive
```

**מה הפלט מראה:** הוגדרו כללי כניסה לפורטים `22/tcp` (SSH) ו-`80/tcp` (Nginx) בלבד (פורט `8000` ממילא מאזין רק על `127.0.0.1`). ה-firewall נשאר `inactive` במכוון ב-WSL2 כדי לא להתנגש עם חוקי `iptables`/`FORWARD` של Docker בשלב הבא (הגנת המעטפת מתבצעת ע"י ה-Hyper-V firewall של Windows).
