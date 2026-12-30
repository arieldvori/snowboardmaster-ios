# מדריך התקנה חינמי (0 ₪) לאייפון של החבר — SideStore + GitHub Actions

מדריך זה מסביר איך אתה (ממחשב Windows, בלי Mac ובלי לשלם לאפל $99 לשנה) מייצר את קובץ ההתקנה לאייפון (`SnowboardMasterGudauri.ipa`), ואיך החבר שלך מתקין אותו על האייפון שלו בחינם כך שהוא יישאר פעיל גם במהלך כל החופשה בגודאורי.

---

## חלק א׳ — אצלך ב-Windows: העלאה ל-GitHub והורדת ה-`.ipa` (2 דקות)

1. צור ריפוזיטורי חדש ב-GitHub (למשל `snowboardmaster-ios` — מומלץ **Public** כדי שדקות הבנייה על `macos-latest` ב-GitHub Actions יהיו **בחינם ללא הגבלה**).
2. הרץ בתיקייה `C:\Users\ariel\repos\snowboardmaster-ios`:
   ```powershell
   git add .
   git commit -m "Initial iOS SnowboardMaster Gudauri release"
   git branch -M main
   git remote add origin https://github.com/<YOUR_GITHUB_USER>/snowboardmaster-ios.git
   git push -u origin main
   ```
3. היכנס ללשונית **Actions** בריפו ב-GitHub:
   - תראה ריצה בשם **Build Gudauri iOS IPA (Unsigned for SideStore)**.
   - תוך ~2–3 דקות היא תסתיים בירוק.
   - גלול לתחתית עמוד הריצה תחת **Artifacts** והורד את **`SnowboardMasterGudauri-iOS-IPA`** (בתוך ה-ZIP נמצא הקובץ **`SnowboardMasterGudauri.ipa`**).
   - שלח את הקובץ `SnowboardMasterGudauri.ipa` לחבר בוואטסאפ / טלגרם / דרייב! *(או תייג גרסה `git tag v1.0.0 && git push --tags` כדי לקבל קישור הורדה ישיר תחת Releases).*

---

## חלק ב׳ — אצל החבר עם האייפון: התקנה חד-פעמית של SideStore (בחינם)

בחשבון Apple ID רגיל וחינמי, אפל דורשת "רענון חתימה" כל 7 ימים. היתרון של **SideStore** (קוד פתוח וחינמי) הוא שאחרי ההגדרה הראשונית במחשב, **האייפון מרענן את עצמו לבד דרך Wi-Fi במלון בגודאורי בלי שום צורך במחשב!**

### שלב 1: התקנה ראשונית (פעם אחת בבית לפני הטיסה, מול מחשב Windows או Mac)
1. החבר נכנס לאתר הרשמי **[sidestore.io](https://sidestore.io)** ומבצע את מדריך ה-Getting Started הקצר (לוקח כ-10 דקות פעם אחת בלבד):
   - באייפון: מפעיל **מצב מפתח** (`Settings -> Privacy & Security -> Developer Mode -> ON`).
   - במחשב: מתקין `iTunes` ו-`iCloud` (גרסאות האתר של אפל, לא מ-Microsoft Store), מתקין `SideServer` ומייצר קובץ זיווג (`JitterbugPair` / Pairing File) לחיבור האייפון ב-USB פעם אחת.
   - מתקין את אפליקציית **StosVPN** או **WireGuard** (לפי ההנחיה באתר `sidestore.io` — זה VPN פנימי על המכשיר עצמו שמאפשר לאייפון לחדש חתימה בלי מחשב).
   - מתחבר בתוך **SideStore** עם ה-**Apple ID החינמי** שלו.

### שלב 2: התקנת האפליקציה `Gudauri Master`
1. החבר שומר את הקובץ **`SnowboardMasterGudauri.ipa`** ששלחת לו באפליקציית **Files (קבצים)** באייפון.
2. פותח את **SideStore** -> עובר לטאב **My Apps** -> לוחץ על **`+`** בפינה העליונה -> בוחר את `SnowboardMasterGudauri.ipa`.
3. אם SideStore שואל לגבי App Extensions / הרשאות — בוחרים **Keep Extensions / Continue**.
4. תוך כמה שניות **Gudauri Master** מופיעה על מסך הבית של האייפון!

---

## חלק ג׳ — שתי הגדרות חשובות באייפון של החבר לפני שעולים להר

1. **הקלטת GPS כל היום בכיס עם מסך נעול (`Always`)**:
   - בפעם הראשונה שהוא לוחץ **Start Riding Gudauri**, הוא מאשר מיקום (`Allow While Using App`).
   - מיד לאחר מכן נכנס ב-iPhone ל-`Settings -> Privacy & Security -> Location Services -> Gudauri Master` ובוחר **`Always`** (עם `Precise Location` דולק).
   - מעכשיו הוא יכול ללחוץ Start בבוקר, לנעול את המסך ולשים את האייפון בכיס המעיל — האפליקציה תקליט ברקע את כל הירידות, המעליות, הברומטר והקפיצות!

2. **רענון אוטומטי של תוקף 7 הימים ב-Wi-Fi (כדי שלא יפוג באמצע החופשה)**:
   - כל 4–5 ימים כשהוא ב-Wi-Fi במלון, הוא פשוט פותח את **SideStore** ולוחץ **Refresh All** (לוקח 5 שניות, בלי מחשב).
   - **בונוס — אוטומציה מלאה**: באפליקציית **Shortcuts (קיצורי דרך)** המובנית באייפון -> טאב **Automation** -> יוצרים אוטומציה יומית (למשל ב-22:00 בערב, עם `Run Immediately` בלי לשאול) שמפעילה את הפעולה **Refresh All Apps** של SideStore כשמחוברים ל-Wi-Fi. כך האפליקציה לא פגה לעולם!
