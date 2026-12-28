# Docker & Docker Compose Runbook — `shortlink`

מדריך תפעולי קצר לבנייה, סריקה, הרצה, גישה למסד הנתונים וניהול Persistence עבור סטאק ה-Docker (`app` + `PostgreSQL`).

---

## 1. בניית האימג' וסריקת אבטחה (Build & Trivy)

```bash
# בנייה מקומית עם גרסת אפליקציה בזמן build
docker build -t shortlink:local --build-arg APP_VERSION=0.2.0 .

# סריקת אבטחה (שער איכות: נכשל ב-exit 1 אם קיימת פגיעות HIGH/CRITICAL עם תיקון)
trivy image --exit-code 1 --severity HIGH,CRITICAL --ignore-unfixed shortlink:local
```

> **הערת GHCR (Docker Engine 29+):** בעת בנייה לדחיפה ידנית ל-GHCR עם PAT של `write:packages`, מוסיפים `--provenance=false --sbom=false` כדי למנוע יצירת attestation manifest שנדחה ב-`denied`.

---

## 2. הרצת הסטאק עם Docker Compose

יוצרים קובץ `.env` מקומי (מוחרג מ-Git ב-`.gitignore`) עם סיסמה אקראית:

```bash
cp .env.example .env
sed -i "s/change-me/$(openssl rand -hex 12)/" .env
git check-ignore .env
```

מרימים את השירותים וממתינים ששניהם במצב `healthy`:

```bash
docker compose up -d --build --wait
docker compose ps
docker compose logs --tail 20 app
```

בדיקות מהירות:

```bash
curl -s localhost:8000/readyz
curl -s localhost:8000/version
```

---

## 3. כניסה למסד הנתונים (PostgreSQL)

`db` אינו חשוף לפורט על ה-Host ונגיש רק בתוך רשת ה-Docker הפנימית. נכנסים אליו דרך `docker compose exec`:

```bash
# מעטפת psql אינטראקטיבית
docker compose exec db psql -U shortlink -d shortlink

# שאילתה חד-פעמית (ללא TTY בסקריפטים מוסיפים -T)
docker compose exec db psql -U shortlink -d shortlink -c 'SELECT code, target_url, clicks FROM links;'
```

---

## 4. `docker compose down` לעומת `docker compose down -v`

| פקודה | מה נמחק | מה נשמר | שימוש |
| :--- | :--- | :--- | :--- |
| `docker compose down` | קונטיינרים (`app`, `db`) ורשת ה-bridge (`shortlink-devops_default`) | **ה-named volume (`pgdata`) וכל נתוני ה-PostgreSQL נשמרים** | עצירה/הפעלה שגרתית, עדכון גרסה, שחרור פורטים |
| `docker compose down -v` | קונטיינרים, רשת **וגם כל ה-named volumes (`pgdata`)** | כלום — ה-DB ייווצר ריק בהרמה הבאה | איפוס מלא בסביבת פיתוח/בדיקות בלבד (**מסוכן ב-production**) |
