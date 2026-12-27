# אבטחת נתונים (Data safety)

נכון לקוד של גרסה 43. אם מוסיפים שירות חדש, צריך לעדכן גם כאן.

**שאלות פתיחה**
- Does your app collect or share user data? **Yes**
- Is all data encrypted in transit? **Yes**
- Can users request deletion? **Yes**: בתוך המשחק, הגדרות > שפה, פרטיות ועזרה > מחיקת כל הנתונים שלי
- Account creation: **אין הרשמה** (מזהה אנונימי נוצר לבד)

| סוג נתון | Collected | Shared | חובה או בחירה | מטרה |
|---|---|---|---|---|
| Precise location | כן | לא (*) | בחירה, רק במשחק עם חברים | App functionality |
| Approximate location | כן | כן, AdMob | בחירה | Advertising, App functionality |
| Name (שם השחקן) | כן | לא | חובה | App functionality |
| User IDs (מזהה אנונימי) | כן | לא | חובה | App functionality, Analytics |
| Purchase history | כן | לא | בחירה | App functionality |
| App interactions | כן | כן, AdMob | בחירה | Analytics, Advertising |
| Other user-generated content (דיווח על בעיה) | כן | לא | בחירה | App functionality |
| Crash logs, Diagnostics | כן | כן, AdMob | בחירה | Analytics |
| Device or other IDs (מזהה פרסום) | כן | כן, AdMob | בחירה | Advertising, Fraud prevention |

(*) המיקום מועבר לשחקנים אחרים בחדר כחלק מהמשחק, בפעולה שהשחקן בוחר. Google לא מגדירה זאת כ-Sharing כשהמשתמש יוזם את ההעברה ומבין אותה.

**Photos and videos: לא.** תמונת המצלמה מעובדת בטלפון ולא יוצאת ממנו.

השורות של AdMob נכונות רק כש-Google AdMob פועל. לפני ההגשה כדאי להשוות לדף "Google Mobile Ads SDK: data disclosure" של Google, שמתעדכן מדי פעם.
