import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's languages, in the column order of [_table].
class Lang {
  static const codes = ['he', 'en', 'ar', 'ru', 'es', 'fr', 'de', 'pt', 'hi', 'zh'];
  static const names = ['עברית', 'English', 'العربية', 'Русский', 'Español', 'Français', 'Deutsch', 'Português', 'हिन्दी', '中文'];

  /// Index into [codes]. Listen to it to rebuild when the language changes.
  static final ValueNotifier<int> index = ValueNotifier(1);

  /// False until the player has picked a language once.
  static bool chosen = false;

  static String get code => codes[index.value];
  static bool get rtl => code == 'he' || code == 'ar';
  static TextDirection get direction => rtl ? TextDirection.rtl : TextDirection.ltr;

  /// The display font (Teko) is very narrow and has no Hebrew, Arabic,
  /// Cyrillic or Chinese; the fallback font is wider, so draw it smaller.
  static double get k => const {'he', 'ar', 'ru', 'zh'}.contains(code) ? 0.74 : 1.0;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final saved = codes.indexOf(p.getString('lang') ?? '');
    chosen = saved >= 0;
    if (chosen) {
      index.value = saved;
    } else {
      // suggest the phone's own language on the first launch
      final sys = codes.indexOf(WidgetsBinding.instance.platformDispatcher.locale.languageCode.replaceFirst('iw', 'he'));
      index.value = sys >= 0 ? sys : 1;
    }
  }

  static Future<void> set(int i) async {
    index.value = i;
    chosen = true;
    final p = await SharedPreferences.getInstance();
    await p.setString('lang', codes[i]);
  }

  static Iterable<String> get keys => _table.keys;
  static List<String> columns(String key) => _table[key]!.split('|');
}

/// Text for [key] in the current language; {0}, {1} are filled from [args].
String t(String key, [List<Object> args = const []]) {
  final row = _table[key];
  if (row == null) return key;
  var s = row.split('|')[Lang.index.value];
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Same as [t], for places where a local variable is already called t.
String tr(String key, [List<Object> args = const []]) => t(key, args);

// he | en| en | ar | ru | es | fr | de | pt | hi | zh
const _table = <String, String>{
  // menu
  'loading': "טוען|LOADING|جارٍ التحميل|ЗАГРУЗКА|CARGANDO|CHARGEMENT|LÄDT|CARREGANDO|लोड हो रहा है|加载中",
  'choose_language': "בחרו שפה|CHOOSE LANGUAGE|اختر اللغة|ВЫБЕРИТЕ ЯЗЫК|ELIGE IDIOMA|CHOISIS LA LANGUE|SPRACHE WÄHLEN|ESCOLHA O IDIOMA|भाषा चुनें|选择语言",
  'language': "שפה|Language|اللغة|Язык|Idioma|Langue|Sprache|Idioma|भाषा|语言",
  'home': "בית|HOME|الرئيسية|ГЛАВНАЯ|INICIO|ACCUEIL|START|INÍCIO|होम|主页",
  'blasters': "נשקים|WEAPONS|الأسلحة|ОРУЖИЕ|ARMAS|ARMES|WAFFEN|ARMAS|हथियार|武器",
  'standings': "טבלה|RANKING|الترتيب|РЕЙТИНГ|RANKING|CLASSEMENT|RANGLISTE|RANKING|रैंकिंग|排行榜",
  'store': "חנות|STORE|المتجر|МАГАЗИН|TIENDA|BOUTIQUE|SHOP|LOJA|स्टोर|商店",
  'sale': "מבצע|SALE|تخفيض|СКИДКА|OFERTA|PROMO|SALE|OFERTA|सेल|特惠",
  'play': "שחק|PLAY|العب|ИГРАТЬ|JUGAR|JOUER|SPIELEN|JOGAR|खेलें|开始",
  'operator': "לוחם|OPERATOR|مقاتل|БОЕЦ|OPERADOR|AGENT|KÄMPFER|OPERADOR|ऑपरेटर|特工",
  'shirt': "חולצה: {0}|Shirt: {0}|القميص: {0}|Футболка: {0}|Camiseta: {0}|T-shirt : {0}|Shirt: {0}|Camisa: {0}|शर्ट: {0}|上衣：{0}",
  'factory': "מקורי|FACTORY|أصلي|СТАНДАРТ|DE FÁBRICA|D'ORIGINE|STANDARD|DE FÁBRICA|मानक|原厂",
  'rare': "נדיר|RARE|نادر|РЕДКОЕ|RARO|RARE|SELTEN|RARO|दुर्लभ|稀有",
  'uncommon': "לא שכיח|UNCOMMON|غير شائع|НЕОБЫЧНОЕ|POCO COMÚN|PEU COMMUN|UNGEWÖHNLICH|INCOMUM|असामान्य|罕见",
  'epic': "אפי|EPIC|ملحمي|ЭПИЧЕСКОЕ|ÉPICO|ÉPIQUE|EPISCH|ÉPICO|महाकाव्य|史诗",
  'connecting': "מתחבר…|Connecting…|جارٍ الاتصال…|Подключение…|Conectando…|Connexion…|Verbinden…|Conectando…|कनेक्ट हो रहा है…|连接中…",
  'conn_err': "בעיית חיבור לשרת. בדקו אינטרנט ונסו שוב.|Can't reach the server. Check your internet and try again.|تعذر الاتصال بالخادم. تحقق من الإنترنت وحاول مجددًا.|Нет связи с сервером. Проверьте интернет и попробуйте снова.|No hay conexión con el servidor. Revisa internet e inténtalo de nuevo.|Serveur injoignable. Vérifie ta connexion et réessaie.|Server nicht erreichbar. Prüfe das Internet und versuche es erneut.|Sem conexão com o servidor. Verifique a internet e tente de novo.|सर्वर से कनेक्ट नहीं हो सका। इंटरनेट जाँचें और फिर कोशिश करें।|无法连接服务器，请检查网络后重试。",
  'banned': "החשבון הזה הושעה ממשחקים מקוונים.|This account is suspended from online games.|تم إيقاف هذا الحساب عن اللعب عبر الإنترنت.|Этот аккаунт заблокирован в онлайн-играх.|Esta cuenta está suspendida del juego en línea.|Ce compte est suspendu des parties en ligne.|Dieses Konto ist für Online-Spiele gesperrt.|Esta conta está suspensa dos jogos online.|यह खाता ऑनलाइन गेम से निलंबित है।|此账号已被禁止联机游戏。",
  'maintenance': "המשחק בתחזוקה, נחזור בקרוב|The game is under maintenance, back soon|اللعبة تحت الصيانة، سنعود قريبًا|Технические работы, скоро вернёмся|Juego en mantenimiento, volvemos pronto|Jeu en maintenance, de retour bientôt|Wartungsarbeiten, wir sind bald zurück|Jogo em manutenção, voltamos em breve|गेम का रखरखाव चल रहा है, जल्द लौटेंगे|游戏维护中，很快回来",
  'gift': "קיבלת {0} מטבעות מתנה!|You received {0} gift coins!|حصلت على {0} عملة هدية!|Вы получили {0} монет в подарок!|¡Recibiste {0} monedas de regalo!|Tu as reçu {0} pièces en cadeau !|Du hast {0} Münzen geschenkt bekommen!|Você ganhou {0} moedas de presente!|आपको {0} सिक्के उपहार में मिले!|你获得了{0}枚赠送金币！",

  // settings
  'settings': "הגדרות|SETTINGS|الإعدادات|НАСТРОЙКИ|AJUSTES|RÉGLAGES|EINSTELLUNGEN|CONFIGURAÇÕES|सेटिंग्स|设置",
  'welcome': "ברוך הבא, לוחם|WELCOME, OPERATOR|أهلًا أيها المقاتل|ДОБРО ПОЖАЛОВАТЬ, БОЕЦ|BIENVENIDO, OPERADOR|BIENVENUE, AGENT|WILLKOMMEN, KÄMPFER|BEM-VINDO, OPERADOR|स्वागत है, ऑपरेटर|欢迎，特工",
  'player_name': "שם שחקן|Player name|اسم اللاعب|Имя игрока|Nombre de jugador|Nom du joueur|Spielername|Nome do jogador|खिलाड़ी का नाम|玩家名称",
  'name_hint': "השם שיופיע לכולם|The name everyone will see|الاسم الذي يراه الجميع|Имя, которое увидят все|El nombre que verán todos|Le nom visible par tous|Der Name, den alle sehen|O nome que todos verão|जो नाम सबको दिखेगा|所有人看到的名称",
  'shirt_q': "צבע החולצה שלבשתם היום (ככה המשחק יודע במי פגעו)|The shirt color you're wearing today (so the game knows who was hit)|لون القميص الذي ترتديه اليوم (لتعرف اللعبة من أُصيب)|Цвет вашей футболки сегодня (так игра узнаёт, в кого попали)|El color de tu camiseta hoy (así el juego sabe a quién le dieron)|La couleur de ton t-shirt aujourd'hui (pour savoir qui est touché)|Deine Shirtfarbe heute (so erkennt das Spiel, wer getroffen wurde)|A cor da sua camisa hoje (assim o jogo sabe quem foi atingido)|आज आपकी शर्ट का रंग (ताकि गेम जान सके किसे गोली लगी)|你今天的上衣颜色（用于判断谁被击中）",
  'laser_color': "צבע הלייזר|Laser color|لون الليزر|Цвет лазера|Color del láser|Couleur du laser|Laserfarbe|Cor do laser|लेज़र का रंग|激光颜色",
  'vibration': "רטט ביריות|Vibrate when firing|اهتزاز عند الإطلاق|Вибрация при стрельбе|Vibrar al disparar|Vibration au tir|Vibration beim Schießen|Vibrar ao atirar|फायर पर कंपन|射击震动",
  'music': "מוזיקה בלובי|Lobby music|موسيقى القائمة|Музыка в меню|Música del menú|Musique du menu|Menümusik|Música do menu|मेन्यू संगीत|大厅音乐",
  'ambience': "אווירת קרב ברקע המשחק|Battle sounds in game|أصوات المعركة أثناء اللعب|Звуки боя в игре|Sonidos de batalla en la partida|Bruits de bataille en jeu|Schlachtgeräusche im Spiel|Sons de batalha na partida|खेल में युद्ध की आवाज़ें|游戏内战场音效",
  'focus_mode': "מצב ריכוז|Focus mode|وضع التركيز|Режим фокуса|Modo concentración|Mode concentration|Fokusmodus|Modo foco|फ़ोकस मोड|专注模式",
  'focus_short': "שיחות והתראות מושתקות כל עוד המשחק פתוח|Calls and notifications stay silent while the game is open|تبقى المكالمات والإشعارات صامتة أثناء فتح اللعبة|Звонки и уведомления без звука, пока игра открыта|Llamadas y avisos en silencio mientras el juego está abierto|Appels et notifications en silence tant que le jeu est ouvert|Anrufe und Mitteilungen bleiben stumm, solange das Spiel offen ist|Chamadas e notificações em silêncio com o jogo aberto|खेल खुला रहने तक कॉल और सूचनाएं मौन रहती हैं|游戏打开时来电和通知保持静音",
  'focus_desc': "כל עוד המשחק פתוח, שיחות והודעות לא יצלצלו ולא יקפצו על המסך. ביציאה מהמשחק הכול חוזר לקדמותו. שעון מעורר ימשיך לעבוד.|While the game is open, calls and messages won't ring or pop up. Everything goes back to normal when you leave. Alarms still work.|أثناء فتح اللعبة لن ترن المكالمات والرسائل ولن تظهر على الشاشة. يعود كل شيء كما كان عند الخروج. المنبهات تبقى تعمل.|Пока игра открыта, звонки и сообщения не звучат и не всплывают. После выхода всё станет как прежде. Будильники работают.|Mientras el juego esté abierto, las llamadas y los mensajes no sonarán ni aparecerán en pantalla. Al salir, todo vuelve a la normalidad. Las alarmas siguen funcionando.|Tant que le jeu est ouvert, les appels et messages ne sonnent pas et ne s'affichent pas. Tout redevient normal en quittant. Les alarmes fonctionnent toujours.|Solange das Spiel offen ist, klingeln Anrufe und Nachrichten nicht und erscheinen nicht. Beim Verlassen ist alles wie vorher. Wecker funktionieren weiter.|Com o jogo aberto, chamadas e mensagens não tocam nem aparecem na tela. Ao sair, tudo volta ao normal. Os alarmes continuam funcionando.|खेल खुला रहने तक कॉल और संदेश न बजेंगे, न स्क्रीन पर आएंगे। बाहर निकलते ही सब पहले जैसा हो जाएगा। अलार्म चलते रहेंगे।|游戏打开时，来电和消息不会响铃或弹出。退出后一切恢复原样。闹钟仍然有效。",
  'focus_how': "בלחיצה על אישור ייפתח מסך של הטלפון. הפעילו שם את Laser Live וחזרו למשחק.|Tap Allow to open a phone settings screen. Turn on Laser Live there and come back.|اضغط على سماح لفتح شاشة إعدادات الهاتف. فعّل Laser Live ثم عد إلى اللعبة.|Нажмите «Разрешить»: откроются настройки телефона. Включите там Laser Live и вернитесь.|Pulsa Permitir para abrir los ajustes del teléfono. Activa Laser Live y vuelve al juego.|Appuyez sur Autoriser pour ouvrir les réglages du téléphone. Activez Laser Live puis revenez.|Tippe auf Erlauben, um die Telefoneinstellungen zu öffnen. Schalte Laser Live ein und kehre zurück.|Toque em Permitir para abrir os ajustes do telefone. Ative o Laser Live e volte ao jogo.|अनुमति दें दबाने पर फ़ोन की सेटिंग खुलेगी। वहां Laser Live चालू करें और वापस आएं।|点击允许会打开手机设置。在那里开启 Laser Live，然后返回游戏。",
  'focus_ok': "אישור|ALLOW|سماح|РАЗРЕШИТЬ|PERMITIR|AUTORISER|ERLAUBEN|PERMITIR|अनुमति दें|允许",
  'focus_later': "לא עכשיו|NOT NOW|ليس الآن|НЕ СЕЙЧАС|AHORA NO|PLUS TARD|NICHT JETZT|AGORA NÃO|अभी नहीं|暂不",
  'volume': "עוצמת צלילים|Sound volume|مستوى الصوت|Громкость|Volumen|Volume|Lautstärke|Volume|आवाज़|音量",
  'lets_go': "יוצאים לדרך|LET'S GO|هيا بنا|ВПЕРЁД|¡VAMOS!|C'EST PARTI|LOS GEHT'S|VAMOS LÁ|चलो शुरू करें|出发",
  'save': "שמירה|SAVE|حفظ|СОХРАНИТЬ|GUARDAR|ENREGISTRER|SPEICHERN|SALVAR|सहेजें|保存",

  // colours
  'red': "אדום|Red|أحمر|Красный|Rojo|Rouge|Rot|Vermelho|लाल|红色",
  'blue': "כחול|Blue|أزرق|Синий|Azul|Bleu|Blau|Azul|नीला|蓝色",
  'green': "ירוק|Green|أخضر|Зелёный|Verde|Vert|Grün|Verde|हरा|绿色",
  'yellow': "צהוב|Yellow|أصفر|Жёлтый|Amarillo|Jaune|Gelb|Amarelo|पीला|黄色",
  'orange': "כתום|Orange|برتقالي|Оранжевый|Naranja|Orange|Orange|Laranja|नारंगी|橙色",
  'purple': "סגול|Purple|بنفسجي|Фиолетовый|Morado|Violet|Lila|Roxo|बैंगनी|紫色",
  'black': "שחור|Black|أسود|Чёрный|Negro|Noir|Schwarz|Preto|काला|黑色",
  'white': "לבן|White|أبيض|Белый|Blanco|Blanc|Weiß|Branco|सफ़ेद|白色",
  'gray': "אפור|Gray|رمادي|Серый|Gris|Gris|Grau|Cinza|स्लेटी|灰色",
  'cyan': "תכלת|Cyan|سماوي|Голубой|Celeste|Cyan|Türkis|Ciano|आसमानी|青色",

  // modes
  'laser_tag': "לייזר טאג|LASER TAG|ليزر تاغ|ЛАЗЕРТАГ|LASER TAG|LASER TAG|LASERTAG|LASER TAG|लेज़र टैग|激光对战",
  'solo': "אימון|SOLO|فردي|СОЛО|SOLO|SOLO|SOLO|SOLO|सोलो|单人",
  'solo_sub': "אימון מול לוחמים או רחפנים|Train against soldiers or drones|تدريب ضد جنود أو طائرات مسيّرة|Тренировка против солдат или дронов|Entrena contra soldados o drones|Entraînement contre soldats ou drones|Training gegen Soldaten oder Drohnen|Treine contra soldados ou drones|सैनिकों या ड्रोन के खिलाफ अभ्यास|对抗士兵或无人机训练",
  'ffa': "כל אחד לעצמו|FREE FOR ALL|الجميع ضد الجميع|КАЖДЫЙ ЗА СЕБЯ|TODOS CONTRA TODOS|CHACUN POUR SOI|JEDER GEGEN JEDEN|TODOS CONTRA TODOS|सब बनाम सब|自由混战",
  'ffa_sub': "המנצח אחד|Only one winner|فائز واحد فقط|Победит только один|Solo gana uno|Un seul gagnant|Nur einer gewinnt|Só um vence|सिर्फ एक विजेता|只有一个赢家",
  'teams': "קבוצות|TEAMS|فرق|КОМАНДЫ|EQUIPOS|ÉQUIPES|TEAMS|EQUIPES|टीमें|团队",
  'teams_sub': "אדומים מול כחולים|Red vs blue|الأحمر ضد الأزرق|Красные против синих|Rojos contra azules|Rouges contre bleus|Rot gegen Blau|Vermelhos contra azuis|लाल बनाम नीला|红队对蓝队",
  'teams_desc': "שתי קבוצות. כל אחד בטלפון שלו, באותו חדר משחק.|Two teams. Everyone on their own phone, in the same game room.|فريقان. كل لاعب على هاتفه في نفس الغرفة.|Две команды. Каждый со своим телефоном, в одной комнате.|Dos equipos. Cada uno con su móvil, en la misma sala.|Deux équipes. Chacun sur son téléphone, dans la même salle.|Zwei Teams. Jeder am eigenen Handy, im selben Raum.|Duas equipes. Cada um no seu celular, na mesma sala.|दो टीमें। हर कोई अपने फोन पर, एक ही रूम में।|两支队伍，各用自己的手机，进入同一房间。",
  'ffa_desc': "כל אחד לעצמו. המארח בוחר נשק אחד לכולם.|Everyone for themselves. The host picks one weapon for all.|كل لاعب لنفسه. المضيف يختار سلاحًا واحدًا للجميع.|Каждый за себя. Хост выбирает одно оружие для всех.|Cada uno por su cuenta. El anfitrión elige un arma para todos.|Chacun pour soi. L'hôte choisit une arme pour tous.|Jeder für sich. Der Host wählt eine Waffe für alle.|Cada um por si. O anfitrião escolhe uma arma para todos.|हर कोई अपने लिए। होस्ट सबके लिए एक हथियार चुनता है।|各自为战，房主为所有人选择一种武器。",
  'team_battle': "קרב קבוצות|TEAM BATTLE|معركة فرق|КОМАНДНЫЙ БОЙ|BATALLA EN EQUIPO|COMBAT D'ÉQUIPE|TEAMKAMPF|BATALHA EM EQUIPE|टीम लड़ाई|团队战",
  'sniper_duel': "דו-קרב צלפים|SNIPER DUEL|مبارزة القناصين|ДУЭЛЬ СНАЙПЕРОВ|DUELO DE FRANCOTIRADORES|DUEL DE SNIPERS|SCHARFSCHÜTZEN-DUELL|DUELO DE SNIPERS|स्नाइपर द्वंद्व|狙击对决",
  'limited': "לזמן מוגבל|LIMITED TIME|لوقت محدود|ОГРАНИЧЕННОЕ ВРЕМЯ|TIEMPO LIMITADO|DURÉE LIMITÉE|NUR FÜR KURZE ZEIT|TEMPO LIMITADO|सीमित समय|限时",
  'solo_training': "אימון|SOLO TRAINING|تدريب فردي|ТРЕНИРОВКА|ENTRENAMIENTO|ENTRAÎNEMENT|TRAINING|TREINO|सोलो अभ्यास|单人训练",
  'solo_hint': "מתחילים קל: מטרה גדולה וכמעט נייחת, וכל חיסול מקשה|Starts easy: a big, almost still target. Every kill makes it harder|البداية سهلة: هدف كبير شبه ثابت، وكل إقصاء يزيد الصعوبة|Начало лёгкое: большая, почти неподвижная цель. С каждой победой сложнее|Empieza fácil: un blanco grande y casi quieto. Cada baja lo complica|Début facile : une grande cible presque immobile. Chaque élimination corse le jeu|Leichter Start: großes, fast stilles Ziel. Jeder Abschuss macht es schwerer|Começa fácil: alvo grande e quase parado. Cada abate dificulta|शुरुआत आसान: बड़ा, लगभग स्थिर लक्ष्य। हर किल पर कठिन होता है|开始简单：大而几乎静止的目标，每次击杀难度提升",
  'soldiers': "לוחמים|SOLDIERS|جنود|СОЛДАТЫ|SOLDADOS|SOLDATS|SOLDATEN|SOLDADOS|सैनिक|士兵",
  'drones': "רחפנים|DRONES|مسيّرات|ДРОНЫ|DRONES|DRONES|DROHNEN|DRONES|ड्रोन|无人机",
  'create_room': "יצירת חדר|CREATE ROOM|إنشاء غرفة|СОЗДАТЬ КОМНАТУ|CREAR SALA|CRÉER UNE SALLE|RAUM ERSTELLEN|CRIAR SALA|रूम बनाएं|创建房间",
  'join_room': "הצטרפות לחדר|JOIN ROOM|انضمام إلى غرفة|ВОЙТИ В КОМНАТУ|UNIRSE A SALA|REJOINDRE|RAUM BEITRETEN|ENTRAR NA SALA|रूम में जुड़ें|加入房间",
  'join_hint': "הקלידו את קוד החדר שקיבלתם|Type the room code you were given|اكتب رمز الغرفة الذي استلمته|Введите полученный код комнаты|Escribe el código de la sala|Saisis le code de la salle|Gib den Raumcode ein|Digite o código da sala|मिला हुआ रूम कोड लिखें|输入你收到的房间号",
  'join': "הצטרף|JOIN|انضم|ВОЙТИ|UNIRSE|REJOINDRE|BEITRETEN|ENTRAR|जुड़ें|加入",
  'code4': "קוד חדר הוא 4 ספרות|A room code is 4 digits|رمز الغرفة 4 أرقام|Код комнаты: 4 цифры|El código tiene 4 dígitos|Le code comporte 4 chiffres|Ein Raumcode hat 4 Ziffern|O código tem 4 dígitos|रूम कोड 4 अंकों का होता है|房间号为4位数字",
  'no_room': "לא נמצא חדר עם הקוד {0}|No room with code {0}|لا توجد غرفة بالرمز {0}|Комната с кодом {0} не найдена|No hay sala con el código {0}|Aucune salle avec le code {0}|Kein Raum mit dem Code {0}|Nenhuma sala com o código {0}|कोड {0} वाला रूम नहीं मिला|未找到房间{0}",
  'create_fail': "לא הצלחתי ליצור חדר|Couldn't create a room|تعذر إنشاء غرفة|Не удалось создать комнату|No se pudo crear la sala|Impossible de créer la salle|Raum konnte nicht erstellt werden|Não foi possível criar a sala|रूम नहीं बन सका|无法创建房间",
  'try_it': "נסה|TRY IT|جرّب|ПОПРОБОВАТЬ|PROBAR|ESSAYER|TESTEN|TESTAR|आज़माएं|试玩",

  // weapon screen
  'power': "עוצמה|DAMAGE|الضرر|УРОН|DAÑO|DÉGÂTS|SCHADEN|DANO|नुकसान|伤害",
  'fire_rate': "קצב ירי|FIRE RATE|معدل الإطلاق|ТЕМП СТРЕЛЬБЫ|CADENCIA|CADENCE|FEUERRATE|CADÊNCIA|फायर दर|射速",
  'magazine': "מחסנית|MAGAZINE|المخزن|МАГАЗИН|CARGADOR|CHARGEUR|MAGAZIN|CARREGADOR|मैगज़ीन|弹匣",
  'reload_time': "זמן טעינה|RELOAD TIME|زمن التلقيم|ПЕРЕЗАРЯДКА|RECARGA|RECHARGEMENT|NACHLADEN|RECARGA|रीलोड समय|换弹时间",
  'range': "טווח|RANGE|المدى|ДАЛЬНОСТЬ|ALCANCE|PORTÉE|REICHWEITE|ALCANCE|रेंज|射程",
  'per_min': "{0} לדקה|{0} /MIN|{0} /د|{0} /МИН|{0} /MIN|{0} /MIN|{0} /MIN|{0} /MIN|{0} /मिनट|{0} /分",
  'secs': "{0} שנ׳|{0} S|{0} ث|{0} С|{0} S|{0} S|{0} S|{0} S|{0} से|{0} 秒",
  'w_rifle': "רובה סער|Assault rifle|بندقية هجومية|Штурмовая винтовка|Fusil de asalto|Fusil d'assaut|Sturmgewehr|Fuzil de assalto|असॉल्ट राइफल|突击步枪",
  'w_pistol': "אקדח|Pistol|مسدس|Пистолет|Pistola|Pistolet|Pistole|Pistola|पिस्तौल|手枪",
  'w_shotgun': "שוטגאן|Shotgun|بندقية خرطوش|Дробовик|Escopeta|Fusil à pompe|Schrotflinte|Escopeta|शॉटगन|霰弹枪",
  'w_sniper': "צלף|Sniper rifle|بندقية قنص|Снайперская винтовка|Rifle de francotirador|Fusil de précision|Scharfschützengewehr|Rifle de precisão|स्नाइपर राइफल|狙击步枪",
  'd_rifle': "אוטומטי ויציב. נזק קטן לכל כדור, הרבה כדורים. מתפזר כשיורים ברצף מהמותן.|Automatic and steady. Low damage per shot, many shots. Spreads when hip-firing.|آلي وثابت. ضرر قليل لكل طلقة وطلقات كثيرة. يتشتت عند الإطلاق من الخصر.|Автомат, стабильный. Мало урона, много патронов. Разброс при стрельбе от бедра.|Automático y estable. Poco daño por bala, muchas balas. Se dispersa sin apuntar.|Automatique et stable. Peu de dégâts, beaucoup de balles. Se disperse sans viser.|Automatisch und stabil. Wenig Schaden, viele Schüsse. Streut aus der Hüfte.|Automático e estável. Pouco dano por tiro, muitos tiros. Espalha sem mirar.|ऑटोमैटिक और स्थिर। कम नुकसान, ज़्यादा गोलियाँ। बिना निशाना साधे फैलता है।|全自动且稳定。单发伤害低，弹药多，腰射会散射。",
  'd_pistol': "קל ומהיר לטעינה. נזק בינוני, מדויק ביריות בודדות.|Light and quick to reload. Medium damage, accurate single shots.|خفيف وسريع التلقيم. ضرر متوسط ودقيق في الطلقات المفردة.|Лёгкий, быстро перезаряжается. Средний урон, точные одиночные выстрелы.|Ligera y rápida de recargar. Daño medio, precisa tiro a tiro.|Léger et rapide à recharger. Dégâts moyens, précis au coup par coup.|Leicht und schnell nachgeladen. Mittlerer Schaden, präzise Einzelschüsse.|Leve e rápida de recarregar. Dano médio, precisa tiro a tiro.|हल्की, जल्दी रीलोड। मध्यम नुकसान, सटीक एकल शॉट।|轻便，换弹快。伤害中等，单发精准。",
  'd_shotgun': "8 רסיסים בכל ירייה. קטלני מקרוב, מפספס מרחוק. איטי, 6 כדורים.|8 pellets per shot. Deadly up close, misses at range. Slow, 6 shells.|8 كريات في كل طلقة. قاتلة عن قرب وتخطئ عن بعد. بطيئة، 6 طلقات.|8 дробин за выстрел. Смертелен вблизи, промахивается издалека. Медленный, 6 патронов.|8 perdigones por disparo. Letal de cerca, falla de lejos. Lenta, 6 cartuchos.|8 plombs par tir. Mortel de près, imprécis de loin. Lent, 6 cartouches.|8 Kugeln pro Schuss. Tödlich aus der Nähe, ungenau auf Distanz. Langsam, 6 Patronen.|8 chumbos por tiro. Letal de perto, erra de longe. Lenta, 6 cartuchos.|हर शॉट में 8 छर्रे। पास से घातक, दूर से चूकती है। धीमी, 6 गोलियाँ।|每发8颗弹丸。近距离致命，远距离易失准。射速慢，6发。",
  'd_sniper': "טווח ארוך וזום x4. פגיעה בראש = חיסול. מהמותן לא מדויק, צריך לכוון.|Long range, x4 zoom. A headshot kills. Inaccurate from the hip, so aim.|مدى بعيد وتقريب ×4. إصابة الرأس قاتلة. غير دقيقة من الخصر، صوّب أولًا.|Большая дальность, зум x4. В голову: сразу победа. От бедра неточная, цельтесь.|Largo alcance, zoom x4. Un tiro a la cabeza elimina. Hay que apuntar.|Longue portée, zoom x4. Un tir à la tête élimine. Il faut viser.|Große Reichweite, 4x-Zoom. Kopftreffer eliminiert. Ungenau aus der Hüfte.|Longo alcance, zoom x4. Tiro na cabeça elimina. É preciso mirar.|लंबी रेंज, x4 ज़ूम। हेडशॉट से खात्मा। निशाना साधना ज़रूरी है।|射程远，4倍镜。爆头即杀。腰射不准，需要瞄准。",

  // store
  'buy_info': "הרכישה בכסף אמיתי ({0}) תיפתח כשהמשחק יעלה לחנות Google Play.\nבינתיים אפשר להרוויח מטבעות מאימונים, ממשחקים ומהגלגל היומי.|Real-money purchase ({0}) opens when the game is on Google Play.\nUntil then, earn coins from training, matches and the daily spin.|الشراء بالمال ({0}) سيُتاح عند نشر اللعبة على Google Play.\nحتى ذلك الحين اربح العملات من التدريب والمباريات والعجلة اليومية.|Покупка за деньги ({0}) откроется после выхода игры в Google Play.\nА пока зарабатывайте монеты в тренировках, матчах и на колесе.|La compra con dinero real ({0}) se abrirá cuando el juego esté en Google Play.\nMientras tanto, gana monedas entrenando, jugando y con la ruleta diaria.|L'achat réel ({0}) ouvrira à la sortie du jeu sur Google Play.\nEn attendant, gagne des pièces à l'entraînement, en match et avec la roue.|Der Kauf mit Echtgeld ({0}) startet, sobald das Spiel bei Google Play ist.\nBis dahin verdienst du Münzen im Training, in Matches und am Glücksrad.|A compra com dinheiro real ({0}) abre quando o jogo estiver no Google Play.\nAté lá, ganhe moedas em treinos, partidas e na roleta diária.|असली पैसे से खरीद ({0}) गेम के Google Play पर आने पर खुलेगी।\nतब तक अभ्यास, मैच और दैनिक स्पिन से सिक्के कमाएं।|真实货币购买（{0}）将在游戏上架Google Play后开放。\n在此之前可通过训练、比赛和每日转盘赚取金币。",
  'got_it': "הבנתי|Got it|حسنًا|Понятно|Entendido|Compris|Verstanden|Entendi|समझ गया|知道了",
  'buy_for': "לקנות ב-|Buy for |الشراء مقابل |Купить за |Comprar por |Acheter pour |Kaufen für |Comprar por |खरीदें: |购买价格：",
  'cancel': "ביטול|Cancel|إلغاء|Отмена|Cancelar|Annuler|Abbrechen|Cancelar|रद्द करें|取消",
  'buy': "קנייה|Buy|شراء|Купить|Comprar|Acheter|Kaufen|Comprar|खरीदें|购买",
  'unlocked': "{0} נפתח!|{0} unlocked!|تم فتح {0}!|Открыто: {0}!|¡{0} desbloqueado!|{0} débloqué !|{0} freigeschaltet!|{0} desbloqueado!|{0} अनलॉक हुआ!|{0}已解锁！",
  'no_coins': "אין מספיק מטבעות|Not enough coins|لا توجد عملات كافية|Не хватает монет|No tienes monedas suficientes|Pas assez de pièces|Nicht genug Münzen|Moedas insuficientes|पर्याप्त सिक्के नहीं|金币不足",
  'bonus': "+{0}% בונוס|+{0}% bonus|+{0}% إضافي|+{0}% бонус|+{0}% extra|+{0}% bonus|+{0}% Bonus|+{0}% bônus|+{0}% बोनस|+{0}% 奖励",
  'upgrades': "שדרוגים|UPGRADES|الترقيات|УЛУЧШЕНИЯ|MEJORAS|AMÉLIORATIONS|UPGRADES|MELHORIAS|अपग्रेड|升级",
  'grenades': "רימונים|Grenades|قنابل|Гранаты|Granadas|Grenades|Granaten|Granadas|ग्रेनेड|手雷",
  'grenades_desc': "לזריקה באימון לבד, ובחדרים שהמארח מאפשר|For solo training and rooms where the host allows them|للتدريب الفردي وللغرف التي يسمح بها المضيف|Для одиночной тренировки и комнат, где их разрешил хост|Para el entrenamiento en solitario y salas donde el anfitrión las permita|Pour l'entraînement solo et les salons où l'hôte les autorise|Fürs Solo-Training und Räume, in denen der Host sie erlaubt|Para o treino solo e salas onde o anfitrião permitir|अकेले अभ्यास और उन रूम के लिए जहाँ होस्ट अनुमति दे|可用于单人训练和房主允许的房间",
  'laser_item': "לייזר {0}|{0} laser|ليزر {0}|Лазер: {0}|Láser {0}|Laser {0}|Laser {0}|Laser {0}|{0} लेज़र|{0}激光",
  'laser_desc': "צבע אחר לקרן שלך|A different color for your beam|لون مختلف لشعاعك|Другой цвет вашего луча|Otro color para tu rayo|Une autre couleur pour ton rayon|Eine andere Farbe für deinen Strahl|Outra cor para o seu feixe|आपकी किरण का अलग रंग|更换你的光束颜色",
  'daily_spin': "גלגל יומי|DAILY SPIN|العجلة اليومية|КОЛЕСО ДНЯ|RULETA DIARIA|ROUE DU JOUR|TÄGLICHES GLÜCKSRAD|ROLETA DIÁRIA|दैनिक स्पिन|每日转盘",
  'spin_waiting': "סיבוב חינם מחכה לך|A free spin is waiting for you|لديك دورة مجانية|Вас ждёт бесплатное вращение|Tienes un giro gratis|Un tour gratuit t'attend|Eine Gratisdrehung wartet auf dich|Um giro grátis espera por você|मुफ्त स्पिन आपका इंतज़ार कर रहा है|有一次免费转盘等着你",
  'tomorrow': "חוזר מחר|Back tomorrow|يعود غدًا|Снова завтра|Vuelve mañana|De retour demain|Morgen wieder|Volta amanhã|कल फिर|明天再来",
  'free': "חינם|FREE|مجاني|БЕСПЛАТНО|GRATIS|GRATUIT|GRATIS|GRÁTIS|मुफ्त|免费",
  'owned': "בבעלותך|Owned|تملكه|Куплено|Ya lo tienes|Possédé|Im Besitz|Você já tem|आपके पास है|已拥有",
  'laser': "לייזר|LASER|ليزر|ЛАЗЕР|LÁSER|LASER|LASER|LASER|लेज़र|激光",
  'coins_won': "+{0} מטבעות|+{0} coins|+{0} عملة|+{0} монет|+{0} monedas|+{0} pièces|+{0} Münzen|+{0} moedas|+{0} सिक्के|+{0}金币",
  'spins_day': "{0} סיבובים ביום, מתאפס בחצות|{0} spins a day, resets at midnight|{0} دورات يوميًا، تتجدد عند منتصف الليل|{0} вращ. в день, обновление в полночь|{0} giros al día, se reinicia a medianoche|{0} tours par jour, remis à zéro à minuit|{0} Drehungen pro Tag, Reset um Mitternacht|{0} giros por dia, reinicia à meia-noite|रोज़ {0} स्पिन, आधी रात को रीसेट|每天{0}次，午夜重置",
  'spin': "סובב|SPIN|أدر|КРУТИТЬ|GIRAR|TOURNER|DREHEN|GIRAR|घुमाएं|旋转",
  'come_back': "חוזרים מחר|COME BACK TOMORROW|عد غدًا|ПРИХОДИТЕ ЗАВТРА|VUELVE MAÑANA|REVIENS DEMAIN|KOMM MORGEN WIEDER|VOLTE AMANHÃ|कल वापस आएं|明天再来",

  // standings
  'all_time': "כל הזמנים|ALL TIME|كل الأوقات|ЗА ВСЁ ВРЕМЯ|HISTÓRICO|TOUS LES TEMPS|ALLE ZEITEN|GERAL|अब तक|总榜",
  'top50': "50 המובילים  ·  חיסולים|TOP 50  ·  KILLS|أفضل 50  ·  الإقصاءات|ТОП-50  ·  УБИЙСТВА|TOP 50  ·  BAJAS|TOP 50  ·  ÉLIMINATIONS|TOP 50  ·  ABSCHÜSSE|TOP 50  ·  ABATES|टॉप 50  ·  किल|前50名  ·  击杀",
  'refresh': "רענון|REFRESH|تحديث|ОБНОВИТЬ|ACTUALIZAR|ACTUALISER|AKTUALISIEREN|ATUALIZAR|रीफ्रेश|刷新",
  'no_conn': "אין חיבור כרגע|No connection right now|لا يوجد اتصال الآن|Сейчас нет связи|Sin conexión ahora mismo|Pas de connexion pour l'instant|Gerade keine Verbindung|Sem conexão no momento|अभी कनेक्शन नहीं है|当前无网络连接",
  'no_results': "עוד אין תוצאות. שחקו משחק ראשון!|No results yet. Play the first match!|لا نتائج بعد. العب أول مباراة!|Пока нет результатов. Сыграйте первый матч!|Aún no hay resultados. ¡Juega la primera partida!|Pas encore de résultats. Joue le premier match !|Noch keine Ergebnisse. Spiel das erste Match!|Ainda sem resultados. Jogue a primeira partida!|अभी कोई परिणाम नहीं। पहला मैच खेलें!|暂无成绩，来打第一场吧！",
  'wins_n': "{0} נצחונות|{0} WINS|{0} فوز|ПОБЕД: {0}|{0} VICT.|{0} VICT.|{0} SIEGE|{0} VIT.|{0} जीत|{0} 胜",

  // game
  'headshot': "פגיעה בראש|HEADSHOT|إصابة في الرأس|В ГОЛОВУ|A LA CABEZA|TIR À LA TÊTE|KOPFTREFFER|NA CABEÇA|हेडशॉट|爆头",
  'body': "גוף|BODY|الجسم|КОРПУС|CUERPO|CORPS|KÖRPER|CORPO|शरीर|身体",
  'arm': "יד|ARM|الذراع|РУКА|BRAZO|BRAS|ARM|BRAÇO|बाँह|手臂",
  'leg': "רגל|LEG|الساق|НОГА|PIERNA|JAMBE|BEIN|PERNA|पैर|腿部",
  'hit_by': "נפגעת ע״י {0}|Hit by {0}|أصابك {0}|В вас попал {0}|Te dio {0}|Touché par {0}|Getroffen von {0}|Atingido por {0}|{0} ने आपको मारा|被{0}击中",
  'killed_by': "חוסלת ע״י {0}|Eliminated by {0}|أقصاك {0}|Вас устранил {0}|Te eliminó {0}|Éliminé par {0}|Ausgeschaltet von {0}|Eliminado por {0}|{0} ने आपको खत्म किया|被{0}淘汰",
  'gren_hit_by': "נפגעת מרימון של {0}|Hit by {0}'s grenade|أصابتك قنبلة {0}|Граната: {0}|Te dio la granada de {0}|Touché par la grenade de {0}|Von {0}s Granate getroffen|Atingido pela granada de {0}|{0} के ग्रेनेड से चोट|被{0}的手雷炸伤",
  'gren_killed_by': "חוסלת מרימון של {0}|Eliminated by {0}'s grenade|أقصتك قنبلة {0}|Вас устранила граната: {0}|Te eliminó la granada de {0}|Éliminé par la grenade de {0}|Von {0}s Granate ausgeschaltet|Eliminado pela granada de {0}|{0} के ग्रेनेड से खत्म|被{0}的手雷淘汰",
  'cam_perm': "אין הרשאה למצלמה. פתחו הגדרות, אפליקציות, Laser Live, הרשאות, מצלמה.|No camera permission. Open Settings, Apps, this game, Permissions, Camera.|لا يوجد إذن للكاميرا. افتح الإعدادات، التطبيقات، هذه اللعبة، الأذونات، الكاميرا.|Нет доступа к камере. Настройки, Приложения, эта игра, Разрешения, Камера.|Sin permiso de cámara. Abre Ajustes, Aplicaciones, este juego, Permisos, Cámara.|Pas d'accès à la caméra. Paramètres, Applications, ce jeu, Autorisations, Caméra.|Keine Kameraberechtigung. Einstellungen, Apps, dieses Spiel, Berechtigungen, Kamera.|Sem permissão de câmera. Configurações, Apps, este jogo, Permissões, Câmera.|कैमरा अनुमति नहीं है। सेटिंग्स, ऐप्स, यह गेम, अनुमतियाँ, कैमरा खोलें।|没有相机权限。请打开设置、应用、本游戏、权限、相机。",
  'cam_err': "שגיאת מצלמה: {0}|Camera error: {0}|خطأ في الكاميرا: {0}|Ошибка камеры: {0}|Error de cámara: {0}|Erreur de caméra : {0}|Kamerafehler: {0}|Erro na câmera: {0}|कैमरा त्रुटि: {0}|相机错误：{0}",
  'opening_cam': "פותח מצלמה…|Opening camera…|جارٍ فتح الكاميرا…|Открываем камеру…|Abriendo cámara…|Ouverture de la caméra…|Kamera wird geöffnet…|Abrindo a câmera…|कैमरा खुल रहा है…|正在打开相机…",
  'retry': "נסה שוב|Try again|حاول مجددًا|Повторить|Reintentar|Réessayer|Erneut versuchen|Tentar de novo|फिर कोशिश करें|重试",
  'back': "חזרה|Back|رجوع|Назад|Volver|Retour|Zurück|Voltar|वापस|返回",
  'no_enemies': "אין יריבים חיים|No enemies alive|لا يوجد خصوم أحياء|Живых противников нет|No quedan enemigos vivos|Aucun ennemi en vie|Keine lebenden Gegner|Nenhum inimigo vivo|कोई दुश्मन जीवित नहीं|没有存活的敌人",
  'no_enemy_dir': "אין יריב בכיוון הזה|No enemy in that direction|لا خصم في هذا الاتجاه|В этой стороне нет противника|No hay enemigo en esa dirección|Aucun ennemi dans cette direction|Kein Gegner in dieser Richtung|Nenhum inimigo nessa direção|उस दिशा में कोई दुश्मन नहीं|该方向没有敌人",
  'nobody_hit': "אף אחד לא נפגע|Nobody was hit|لم يُصب أحد|Никто не задет|Nadie resultó herido|Personne n'est touché|Niemand getroffen|Ninguém foi atingido|किसी को नहीं लगी|无人被击中",
  'end_drill': "לסיים את האימון?|END THE DRILL?|إنهاء التدريب؟|ЗАКОНЧИТЬ ТРЕНИРОВКУ?|¿TERMINAR EL ENTRENAMIENTO?|TERMINER L'ENTRAÎNEMENT ?|TRAINING BEENDEN?|ENCERRAR O TREINO?|अभ्यास खत्म करें?|结束训练？",
  'leave_match': "לצאת מהמשחק?|LEAVE THE MATCH?|مغادرة المباراة؟|ПОКИНУТЬ МАТЧ?|¿SALIR DE LA PARTIDA?|QUITTER LE MATCH ?|MATCH VERLASSEN?|SAIR DA PARTIDA?|मैच छोड़ें?|离开比赛？",
  'see_results': "תראו איך הלך לכם|See how you did|شاهد أداءك|Посмотрите свой результат|Mira cómo te fue|Découvre ton résultat|Sieh dir dein Ergebnis an|Veja como você foi|देखें आपने कैसा खेला|查看你的成绩",
  'can_return': "אפשר לחזור עם אותו קוד|You can come back with the same code|يمكنك العودة بنفس الرمز|Можно вернуться с тем же кодом|Puedes volver con el mismo código|Tu peux revenir avec le même code|Mit demselben Code kannst du zurückkehren|Você pode voltar com o mesmo código|उसी कोड से वापस आ सकते हैं|可用同一房间号返回",
  'stay': "להישאר|STAY|البقاء|ОСТАТЬСЯ|QUEDARSE|RESTER|BLEIBEN|FICAR|रुकें|留下",
  'leave': "לצאת|LEAVE|مغادرة|ВЫЙТИ|SALIR|QUITTER|VERLASSEN|SAIR|छोड़ें|离开",
  'drill_done': "האימון הסתיים|DRILL DONE|انتهى التدريب|ТРЕНИРОВКА ОКОНЧЕНА|ENTRENAMIENTO COMPLETO|ENTRAÎNEMENT TERMINÉ|TRAINING BEENDET|TREINO CONCLUÍDO|अभ्यास पूरा|训练完成",
  'hits': "פגיעות|Hits|الإصابات|Попадания|Impactos|Touches|Treffer|Acertos|हिट|命中",
  'accuracy': "דיוק|Accuracy|الدقة|Точность|Precisión|Précision|Genauigkeit|Precisão|सटीकता|命中率",
  'headshots': "פגיעות ראש|Headshots|إصابات الرأس|В голову|A la cabeza|Tirs à la tête|Kopftreffer|Na cabeça|हेडशॉट|爆头数",
  'time': "זמן|Time|الوقت|Время|Tiempo|Temps|Zeit|Tempo|समय|时间",
  'soldiers_down': "לוחמים הופלו · גל {0} · שיא {1}|Soldiers down · wave {0} · best {1}|جنود أُسقطوا · الموجة {0} · الأفضل {1}|Солдат убито · волна {0} · рекорд {1}|Soldados abatidos · oleada {0} · récord {1}|Soldats abattus · vague {0} · record {1}|Soldaten besiegt · Welle {0} · Rekord {1}|Soldados abatidos · onda {0} · recorde {1}|सैनिक गिराए · वेव {0} · सर्वश्रेष्ठ {1}|击倒士兵 · 第{0}波 · 最佳{1}",
  'drones_down': "רחפנים הופלו · שלב {0}|Drones down · level {0}|مسيّرات أُسقطت · المستوى {0}|Дронов сбито · уровень {0}|Drones abatidos · nivel {0}|Drones abattus · niveau {0}|Drohnen besiegt · Level {0}|Drones abatidos · nível {0}|ड्रोन गिराए · लेवल {0}|击落无人机 · 第{0}关",
  'coins': "מטבעות|Coins|عملات|Монеты|Monedas|Pièces|Münzen|Moedas|सिक्के|金币",
  'continue': "המשך|CONTINUE|متابعة|ПРОДОЛЖИТЬ|CONTINUAR|CONTINUER|WEITER|CONTINUAR|जारी रखें|继续",
  'small_room': "חדר קטן|SMALL ROOM|غرفة صغيرة|МАЛАЯ КОМНАТА|SALA PEQUEÑA|PETITE PIÈCE|KLEINER RAUM|SALA PEQUENA|छोटा कमरा|小房间",
  'big_space': "מרחב גדול|BIG SPACE|مساحة كبيرة|БОЛЬШОЕ МЕСТО|ESPACIO GRANDE|GRAND ESPACE|GROSSER RAUM|ESPAÇO GRANDE|बड़ी जगह|大空间",
  'precision': "3 ברצף, פגיעה מושלמת! +{0}|PERFECT STREAK! +{0}|سلسلة مثالية! +{0}|ИДЕАЛЬНАЯ СЕРИЯ! +{0}|¡RACHA PERFECTA! +{0}|SÉRIE PARFAITE ! +{0}|PERFEKTE SERIE! +{0}|SEQUÊNCIA PERFEITA! +{0}|परफ़ेक्ट स्ट्रीक! +{0}|完美连击！+{0}",
  'wave': "גל {0}|WAVE {0}|الموجة {0}|ВОЛНА {0}|OLEADA {0}|VAGUE {0}|WELLE {0}|ONDA {0}|वेव {0}|第{0}波",
  'boss_wave': "גל {0} · בוס|WAVE {0} · BOSS|الموجة {0} · الزعيم|ВОЛНА {0} · БОСС|OLEADA {0} · JEFE|VAGUE {0} · BOSS|WELLE {0} · BOSS|ONDA {0} · CHEFE|वेव {0} · बॉस|第{0}波 · 首领",
  'look_left': "< הסתכל שמאלה|< LOOK LEFT|< انظر يسارًا|< СМОТРИ ВЛЕВО|< MIRA A LA IZQUIERDA|< REGARDE À GAUCHE|< NACH LINKS|< OLHE À ESQUERDA|< बाएँ देखें|< 看左边",
  'look_right': "הסתכל ימינה >|LOOK RIGHT >|انظر يمينًا >|СМОТРИ ВПРАВО >|MIRA A LA DERECHA >|REGARDE À DROITE >|NACH RECHTS >|OLHE À DIREITA >|दाएँ देखें >|看右边 >",
  'look_up': "הסתכל למעלה|LOOK UP|انظر للأعلى|СМОТРИ ВВЕРХ|MIRA ARRIBA|REGARDE EN HAUT|NACH OBEN|OLHE PARA CIMA|ऊपर देखें|看上方",
  'look_down': "הסתכל למטה|LOOK DOWN|انظر للأسفل|СМОТРИ ВНИЗ|MIRA ABAJO|REGARDE EN BAS|NACH UNTEN|OLHE PARA BAIXO|नीचे देखें|看下方",
  'waves_down': "רחפנים הופלו · גל {0} · שיא {1}|Drones down · wave {0} · best {1}|مسيّرات أُسقطت · الموجة {0} · الأفضل {1}|Дронов сбито · волна {0} · рекорд {1}|Drones abatidos · oleada {0} · récord {1}|Drones abattus · vague {0} · record {1}|Drohnen besiegt · Welle {0} · Rekord {1}|Drones abatidos · onda {0} · recorde {1}|ड्रोन गिराए · वेव {0} · सर्वश्रेष्ठ {1}|击落无人机 · 第{0}波 · 最佳{1}",
  'level': "שלב {0}|LEVEL {0}|المستوى {0}|УРОВЕНЬ {0}|NIVEL {0}|NIVEAU {0}|LEVEL {0}|NÍVEL {0}|लेवल {0}|第{0}关",
  'level_down': "שלב {0}   ·   {1} חיסולים|LEVEL {0}   ·   {1} DOWN|المستوى {0}   ·   {1} إقصاء|УРОВЕНЬ {0}   ·   УБИТО {1}|NIVEL {0}   ·   {1} BAJAS|NIVEAU {0}   ·   {1} ÉLIM.|LEVEL {0}   ·   {1} BESIEGT|NÍVEL {0}   ·   {1} ABATES|लेवल {0}   ·   {1} किल|第{0}关   ·   击杀{1}",
  'fire': "אש|FIRE|نار|ОГОНЬ|FUEGO|FEU|FEUER|FOGO|फायर|开火",
  'aim': "כוון|AIM|صوّب|ПРИЦЕЛ|APUNTAR|VISER|ZIELEN|MIRAR|निशाना|瞄准",
  'low_ammo': "התחמושת נגמרת|LOW AMMO|الذخيرة منخفضة|МАЛО ПАТРОНОВ|POCA MUNICIÓN|MUNITIONS FAIBLES|WENIG MUNITION|POUCA MUNIÇÃO|गोलियाँ कम हैं|弹药不足",
  'scan_floor': "כוונו את הטלפון לרצפה לתחמושת|POINT THE PHONE AT THE FLOOR FOR AMMO|وجّه الهاتف نحو الأرض للذخيرة|НАВЕДИТЕ ТЕЛЕФОН НА ПОЛ ЗА ПАТРОНАМИ|APUNTA EL MÓVIL AL SUELO PARA MUNICIÓN|VISE LE SOL POUR DES MUNITIONS|HANDY AUF DEN BODEN RICHTEN FÜR MUNITION|APONTE O CELULAR PARA O CHÃO|गोलियों के लिए फोन फर्श की ओर करें|将手机对准地面获取弹药",
  'ammo_plus': "תחמושת +{0}|AMMO +{0}|ذخيرة +{0}|ПАТРОНЫ +{0}|MUNICIÓN +{0}|MUNITIONS +{0}|MUNITION +{0}|MUNIÇÃO +{0}|गोलियाँ +{0}|弹药 +{0}",
  'eliminated': "חוסל|ELIMINATED|تم الإقصاء|УСТРАНЁН|ELIMINADO|ÉLIMINÉ|AUSGESCHALTET|ELIMINADO|खत्म|已淘汰",
  'respawn': "חוזר למשחק בעוד {0}|Back in the game in {0}|العودة إلى اللعبة خلال {0}|Возвращение через {0}|Vuelves en {0}|Retour en jeu dans {0}|Zurück im Spiel in {0}|De volta em {0}|{0} में वापसी|{0}秒后重返战场",
  'victory': "ניצחון|VICTORY|فوز|ПОБЕДА|VICTORIA|VICTOIRE|SIEG|VITÓRIA|जीत|胜利",
  'defeat': "הפסד|DEFEAT|هزيمة|ПОРАЖЕНИЕ|DERROTA|DÉFAITE|NIEDERLAGE|DERROTA|हार|失败",
  'reds_won': "האדומים ניצחו|Red team won|فاز الفريق الأحمر|Победили красные|Ganó el equipo rojo|L'équipe rouge a gagné|Team Rot hat gewonnen|A equipe vermelha venceu|लाल टीम जीती|红队获胜",
  'blues_won': "הכחולים ניצחו|Blue team won|فاز الفريق الأزرق|Победили синие|Ganó el equipo azul|L'équipe bleue a gagné|Team Blau hat gewonnen|A equipe azul venceu|नीली टीम जीती|蓝队获胜",
  'won': "{0} ניצח|{0} won|فاز {0}|Победитель: {0}|Ganó {0}|{0} a gagné|{0} hat gewonnen|{0} venceu|{0} जीता|{0}获胜",
  'score_row': "{0}   פגיעות {1}   חיסולים {2}   מוות {3}|{0}   hits {1}   kills {2}   deaths {3}|{0}   إصابات {1}   إقصاءات {2}   وفيات {3}|{0}   попадания {1}   убийства {2}   смерти {3}|{0}   impactos {1}   bajas {2}   muertes {3}|{0}   touches {1}   éliminations {2}   morts {3}|{0}   Treffer {1}   Abschüsse {2}   Tode {3}|{0}   acertos {1}   abates {2}   mortes {3}|{0}   हिट {1}   किल {2}   मौत {3}|{0}   命中{1}   击杀{2}   死亡{3}",
  'rematch': "משחק חוזר|Rematch|إعادة المباراة|Реванш|Revancha|Revanche|Revanche|Revanche|फिर से मैच|再来一局",
  'your_arena': "הזירה שלך!|THE ARENA IS YOURS!|الساحة لك!|АРЕНА ТВОЯ!|¡LA ARENA ES TUYA!|L'ARÈNE EST À TOI !|DIE ARENA GEHÖRT DIR!|A ARENA É SUA!|मैदान आपका है!|竞技场归你了！",
  'took_down': "{0} הפיל אותך. זה נשאר ככה?|{0} took you down. Leave it at that?|{0} أسقطك. هل ستترك الأمر هكذا؟|{0} уложил тебя. Так и оставишь?|{0} te derribó. ¿Lo dejas así?|{0} t'a eu. Tu en restes là ?|{0} hat dich erledigt. Lässt du das so stehen?|{0} te derrubou. Vai deixar assim?|{0} ने आपको गिराया। ऐसे ही छोड़ेंगे?|{0}击倒了你。就这样算了？",
  'revenge': "נקמה!|REVENGE!|انتقام!|МЕСТЬ!|¡VENGANZA!|VENGEANCE !|RACHE!|VINGANÇA!|बदला!|复仇！",
  'rematch_wait': "מחכים לכולם {0}/{1}|WAITING {0}/{1}|بانتظار الجميع {0}/{1}|ЖДЁМ ВСЕХ {0}/{1}|ESPERANDO {0}/{1}|EN ATTENTE {0}/{1}|WARTEN {0}/{1}|ESPERANDO {0}/{1}|इंतज़ार {0}/{1}|等待 {0}/{1}",
  'rematch_ask': "רוצים משחק חוזר: {0}|Want a rematch: {0}|يريدون إعادة المباراة: {0}|Хотят реванш: {0}|Quieren revancha: {0}|Veulent une revanche : {0}|Wollen eine Revanche: {0}|Querem revanche: {0}|दोबारा मैच चाहते हैं: {0}|想再来一局：{0}",
  'start_now': "להתחיל עכשיו|START NOW|ابدأ الآن|НАЧАТЬ|EMPEZAR YA|LANCER|JETZT STARTEN|COMEÇAR JÁ|अभी शुरू करें|立即开始",
  'rank_bronze': "ארד|Bronze|برونزي|Бронза|Bronce|Bronze|Bronze|Bronze|कांस्य|青铜",
  'rank_silver': "כסף|Silver|فضي|Серебро|Plata|Argent|Silber|Prata|रजत|白银",
  'rank_gold': "זהב|Gold|ذهبي|Золото|Oro|Or|Gold|Ouro|स्वर्ण|黄金",
  'rank_platinum': "פלטינה|Platinum|بلاتيني|Платина|Platino|Platine|Platin|Platina|प्लैटिनम|铂金",
  'rank_diamond': "יהלום|Diamond|ماسي|Алмаз|Diamante|Diamant|Diamant|Diamante|हीरा|钻石",
  'rank_master': "אלוף|Master|محترف|Мастер|Maestro|Maître|Meister|Mestre|मास्टर|大师",
  'rank_legend': "אגדה|Legend|أسطورة|Легенда|Leyenda|Légende|Legende|Lenda|लीजेंड|传奇",
  'back_room': "חזרה לחדר|Back to the room|العودة إلى الغرفة|Назад в комнату|Volver a la sala|Retour à la salle|Zurück zum Raum|Voltar à sala|रूम में वापस|返回房间",

  // room
  'player': "שחקן|Player|لاعب|Игрок|Jugador|Joueur|Spieler|Jogador|खिलाड़ी|玩家",
  'code': "קוד |CODE |الرمز |КОД |CÓDIGO |CODE |CODE |CÓDIGO |कोड |房间号 ",
  'copied': "הקוד הועתק|Code copied|تم نسخ الرمز|Код скопирован|Código copiado|Code copié|Code kopiert|Código copiado|कोड कॉपी हुआ|房间号已复制",
  'hits_mode': "פגיעות|HITS|إصابات|ПОПАДАНИЯ|IMPACTOS|TOUCHES|TREFFER|ACERTOS|हिट|命中数",
  'hp_mode': "חיים ונזק|HEALTH & DAMAGE|صحة وضرر|ЗДОРОВЬЕ И УРОН|VIDA Y DAÑO|VIE ET DÉGÂTS|LEBEN & SCHADEN|VIDA E DANO|हेल्थ और नुकसान|生命与伤害",
  'target': "יעד {0}|TARGET {0}|الهدف {0}|ЦЕЛЬ {0}|META {0}|OBJECTIF {0}|ZIEL {0}|META {0}|लक्ष्य {0}|目标{0}",
  'wear': "לבשו את צבע החולצה שבחרתם והפעילו מיקום|Wear the shirt color you chose and turn on location|ارتدِ لون القميص الذي اخترته وفعّل الموقع|Наденьте футболку выбранного цвета и включите геолокацию|Usa la camiseta del color elegido y activa la ubicación|Porte la couleur choisie et active la localisation|Trage die gewählte Shirtfarbe und aktiviere den Standort|Use a camisa da cor escolhida e ative a localização|चुने हुए रंग की शर्ट पहनें और लोकेशन चालू करें|穿上所选颜色的上衣并开启定位",
  'start': "מתחילים|START MATCH|ابدأ المباراة|НАЧАТЬ МАТЧ|EMPEZAR|LANCER LE MATCH|MATCH STARTEN|COMEÇAR|मैच शुरू करें|开始比赛",
  'waiting': "מחכים לשחקנים|WAITING FOR PLAYERS|بانتظار اللاعبين|ЖДЁМ ИГРОКОВ|ESPERANDO JUGADORES|EN ATTENTE DE JOUEURS|WARTE AUF SPIELER|ESPERANDO JOGADORES|खिलाड़ियों का इंतज़ार|等待玩家",
  'ready': "מוכן|READY|جاهز|ГОТОВ|LISTO|PRÊT|BEREIT|PRONTO|तैयार|准备就绪",
  'you_ready': "אתה · מוכן|YOU · READY|أنت · جاهز|ВЫ · ГОТОВ|TÚ · LISTO|TOI · PRÊT|DU · BEREIT|VOCÊ · PRONTO|आप · तैयार|你 · 就绪",
  'offline': "לא מחובר|OFFLINE|غير متصل|НЕ В СЕТИ|DESCONECTADO|HORS LIGNE|OFFLINE|OFFLINE|ऑफ़लाइन|离线",
  'open': "פנוי|OPEN|شاغر|СВОБОДНО|LIBRE|LIBRE|FREI|LIVRE|खाली|空位",
  'players': "שחקנים {0}|PLAYERS {0}|اللاعبون {0}|ИГРОКИ {0}|JUGADORES {0}|JOUEURS {0}|SPIELER {0}|JOGADORES {0}|खिलाड़ी {0}|玩家 {0}",
  'red_team': "אדומים {0}|RED TEAM {0}|الأحمر {0}|КРАСНЫЕ {0}|ROJOS {0}|ROUGES {0}|TEAM ROT {0}|VERMELHOS {0}|लाल टीम {0}|红队 {0}",
  'blue_team': "כחולים {0}|BLUE TEAM {0}|الأزرق {0}|СИНИЕ {0}|AZULES {0}|BLEUS {0}|TEAM BLAU {0}|AZUIS {0}|नीली टीम {0}|蓝队 {0}",
  'switch': "עבור לכאן|SWITCH|انتقل هنا|ПЕРЕЙТИ|CAMBIAR|CHANGER|WECHSELN|TROCAR|बदलें|换队",
  'mode': "מצב:|Mode:|الوضع:|Режим:|Modo:|Mode :|Modus:|Modo:|मोड:|模式：",
  'hits_to_win': "פגיעות לניצחון:|Hits to win:|إصابات للفوز:|Попаданий для победы:|Impactos para ganar:|Touches pour gagner :|Treffer zum Sieg:|Acertos para vencer:|जीत के लिए हिट:|获胜命中数：",
  'kills_to_win': "חיסולים לניצחון:|Kills to win:|إقصاءات للفوز:|Убийств для победы:|Bajas para ganar:|Éliminations pour gagner :|Abschüsse zum Sieg:|Abates para vencer:|जीत के लिए किल:|获胜击杀数：",
  'goal_hits': "הראשון שפוגע {0} פעמים מנצח|First to land {0} hits wins|أول من يحقق {0} إصابة يفوز|Побеждает первый, кто попадёт {0} раз|Gana el primero en lograr {0} impactos|Le premier à {0} touches gagne|Wer zuerst {0} Treffer landet, gewinnt|Vence quem acertar {0} vezes primeiro|पहले {0} हिट करने वाला जीतेगा|先命中{0}次者获胜",
  'goal_hp': "נזק לפי ראש/גוף/רגל. הראשון ל-{0} חיסולים מנצח|Damage by head/body/leg. First to {0} kills wins|الضرر حسب الرأس/الجسم/الساق. أول من يصل إلى {0} إقصاء يفوز|Урон зависит от места попадания. Побеждает первый с {0} убийствами|Daño según cabeza/cuerpo/pierna. Gana el primero con {0} bajas|Dégâts selon tête/corps/jambe. Le premier à {0} éliminations gagne|Schaden je nach Kopf/Körper/Bein. Wer zuerst {0} Abschüsse hat, gewinnt|Dano por cabeça/corpo/perna. Vence o primeiro com {0} abates|सिर/शरीर/पैर के अनुसार नुकसान। पहले {0} किल वाला जीतेगा|按头/身/腿计算伤害。先达{0}次击杀者获胜",
  'all_weapon': "הנשק של כולם במשחק|Everyone's weapon in this match|سلاح الجميع في المباراة|Оружие для всех в этом матче|El arma de todos en la partida|L'arme de tous dans ce match|Die Waffe für alle in diesem Match|A arma de todos na partida|इस मैच में सबका हथियार|本局所有人的武器",
  'allow_gren': "לאפשר רימונים וציוד|Allow grenades and gear|السماح بالقنابل والعتاد|Разрешить гранаты и снаряжение|Permitir granadas y equipo|Autoriser grenades et équipement|Granaten und Ausrüstung erlauben|Permitir granadas e equipamento|ग्रेनेड और गियर की अनुमति|允许手雷和装备",
  'need_light': "חשוך מדי: צריך יותר אור כדי לזהות סיבוב|Too dark: more light is needed to follow your turning|الإضاءة ضعيفة: يلزم ضوء أكثر لتتبع دورانك|Слишком темно: нужно больше света, чтобы видеть поворот|Muy oscuro: hace falta más luz para seguir tus giros|Trop sombre : il faut plus de lumière pour suivre tes mouvements|Zu dunkel: Mehr Licht nötig, um Drehungen zu erkennen|Muito escuro: é preciso mais luz para seguir seus giros|बहुत अंधेरा है: घूमना पहचानने के लिए ज़्यादा रोशनी चाहिए|太暗了：需要更多光线才能识别转动",
  'gren_aim': "עזוב כדי לזרוק  •  X לביטול|Release to throw  •  X to cancel|اترك للرمي  •  X للإلغاء|Отпустите — бросок  •  X — отмена|Suelta para lanzar  •  X para cancelar|Relâche pour lancer  •  X pour annuler|Loslassen zum Werfen  •  X zum Abbrechen|Solte para lançar  •  X para cancelar|फेंकने के लिए छोड़ें  •  रद्द के लिए X|松开投掷  •  X 取消",
  'gren_hold': "לחיצה ארוכה כדי לכוון רימון|Hold to aim a grenade|اضغط مطولاً لتوجيه القنبلة|Удерживайте, чтобы прицелиться|Mantén pulsado para apuntar|Maintiens pour viser|Gedrückt halten zum Zielen|Segure para mirar|निशाना लगाने के लिए दबाए रखें|长按瞄准手雷",
  'gren_on': "כל אחד משתמש בציוד שקנה בחנות|Everyone uses the gear they bought in the store|كل لاعب يستخدم العتاد الذي اشتراه من المتجر|Каждый использует снаряжение, купленное в магазине|Cada uno usa el equipo que compró en la tienda|Chacun utilise l'équipement acheté en boutique|Jeder nutzt die im Shop gekaufte Ausrüstung|Cada um usa o equipamento que comprou na loja|हर कोई स्टोर से खरीदा गियर इस्तेमाल करता है|每人使用在商店购买的装备",
  'gren_off': "אין לך ציוד. קונים בחנות|No gear yet. Get some in the store|لا عتاد لديك. احصل عليه من المتجر|Нет снаряжения. Загляните в магазин|Sin equipo. Consíguelo en la tienda|Pas d'équipement. Va en boutique|Keine Ausrüstung. Hol sie im Shop|Sem equipamento. Pegue na loja|गियर नहीं है। स्टोर से लें|没有装备，请到商店购买",
  'create': "צור|CREATE|إنشاء|СОЗДАТЬ|CREAR|CRÉER|ERSTELLEN|CRIAR|बनाएं|创建",
  // items, rare guns and the store
  'gear_smoke': "רימון עשן|Smoke grenade|قنبلة دخان|Дымовая граната|Granada de humo|Grenade fumigène|Rauchgranate|Granada de fumaça|स्मोक ग्रेनेड|烟雾弹",
  'gear_frag': "רימון רסס|Frag grenade|قنبلة شظايا|Осколочная граната|Granada de fragmentación|Grenade à fragmentation|Splittergranate|Granada de fragmentação|फ्रैग ग्रेनेड|破片手雷",
  'gear_flash': "רימון הלם|Flashbang|قنبلة صوتية ضوئية|Светошумовая|Granada cegadora|Grenade flash|Blendgranate|Granada de luz|फ्लैशबैंग|闪光弹",
  'gear_emp': "פולס EMP|EMP pulse|نبضة EMP|ЭМИ-граната|Pulso EMP|Impulsion EMP|EMP-Impuls|Pulso EMP|EMP पल्स|电磁脉冲",
  'gear_shield': "לוח מגן|Armor plate|درع واقٍ|Бронеплита|Placa blindada|Plaque de blindage|Panzerplatte|Placa de blindagem|कवच प्लेट|防弹插板",
  'gear_medkit': "ערכת עזרה|Med-kit|حقيبة إسعاف|Аптечка|Botiquín|Trousse de soins|Verbandskasten|Kit médico|मेड-किट|医疗包",
  'gear_drone': "רחפן תקיפה|Attack drone|طائرة هجومية|Ударный дрон|Dron de ataque|Drone d'attaque|Angriffsdrohne|Drone de ataque|अटैक ड्रोन|攻击无人机",
  'gear_radar': "סורק אויבים|Enemy scanner|كاشف الأعداء|Сканер врагов|Escáner de enemigos|Scanner d'ennemis|Feindscanner|Scanner de inimigos|दुश्मन स्कैनर|敌人扫描仪",
  'gd_smoke': "עשן סמיך ממלא ליריב את המסך ל-{0} שניות|Thick smoke fills the enemy's screen for {0} s|دخان كثيف يملأ شاشة العدو لمدة {0} ث|Густой дым закрывает врагу экран на {0} с|Humo denso en la pantalla del rival durante {0} s|Une fumée épaisse couvre l'écran ennemi pendant {0} s|Dichter Rauch füllt {0} s lang den Bildschirm des Gegners|Fumaça densa na tela do inimigo por {0} s|दुश्मन की स्क्रीन पर {0} सेकंड घना धुआँ|浓烟遮住敌人屏幕{0}秒",
  'gd_frag': "נזק לכל מי שקרוב למקום הנפילה|Hurts everyone near where it lands|يؤذي كل من هو قرب مكان السقوط|Ранит всех рядом с местом падения|Daña a todos cerca de donde cae|Blesse tous ceux qui sont près de l'impact|Verletzt alle nahe am Einschlag|Fere todos perto de onde cai|जहाँ गिरे वहाँ आसपास सबको चोट|伤害落点附近的所有人",
  'gd_flash': "מסנוור את היריב ל-{0} שניות|Blinds the enemy for {0} s|يعمي العدو لمدة {0} ث|Ослепляет врага на {0} с|Ciega al rival durante {0} s|Aveugle l'ennemi pendant {0} s|Blendet den Gegner {0} s lang|Cega o inimigo por {0} s|दुश्मन को {0} सेकंड अंधा करता है|致盲敌人{0}秒",
  'gd_emp': "משבש ליריב את המסך ואת הטעינה ל-{0} שניות|Jams the enemy's display and reload for {0} s|يعطّل شاشة العدو وإعادة التلقيم لمدة {0} ث|Глушит врагу экран и перезарядку на {0} с|Bloquea la pantalla y la recarga del rival {0} s|Brouille l'écran et le rechargement ennemis pendant {0} s|Stört {0} s lang Anzeige und Nachladen des Gegners|Bloqueia a tela e a recarga do inimigo por {0} s|दुश्मन का डिस्प्ले और रीलोड {0} सेकंड जाम|干扰敌人显示和换弹{0}秒",
  'gd_shield': "סופג את הפגיעות הבאות במקומך|Takes the next hits for you|يمتص الإصابات التالية بدلاً منك|Принимает следующие попадания на себя|Absorbe los próximos impactos por ti|Encaisse les prochains tirs à ta place|Fängt die nächsten Treffer ab|Absorve os próximos tiros por você|अगली गोलियाँ आपकी जगह झेलता है|替你抵挡接下来的伤害",
  'gd_medkit': "מחזירה חיים באמצע הקרב|Gives back health in mid-fight|يعيد الصحة أثناء القتال|Возвращает здоровье прямо в бою|Recupera vida en pleno combate|Rend de la vie en plein combat|Gibt mitten im Kampf Leben zurück|Recupera vida no meio da luta|लड़ाई के बीच हेल्थ लौटाता है|战斗中恢复生命",
  'gd_drone': "נלחם לצידך {0} שניות ומסמן אויבים|Fights beside you for {0} s and marks enemies|يقاتل إلى جانبك {0} ث ويحدد الأعداء|Сражается рядом {0} с и отмечает врагов|Lucha a tu lado {0} s y marca enemigos|Combat à tes côtés {0} s et marque les ennemis|Kämpft {0} s an deiner Seite und markiert Gegner|Luta ao seu lado por {0} s e marca inimigos|{0} सेकंड साथ लड़ता है और दुश्मन दिखाता है|与你并肩作战{0}秒并标记敌人",
  'gd_radar': "מראה את הכיוון והמרחק של האויבים ל-{0} שניות|Shows where enemies are and how far, for {0} s|يُظهر اتجاه الأعداء ومسافتهم لمدة {0} ث|Показывает направление и расстояние до врагов {0} с|Muestra dirección y distancia de los enemigos {0} s|Montre la direction et la distance des ennemis pendant {0} s|Zeigt {0} s lang Richtung und Abstand der Gegner|Mostra direção e distância dos inimigos por {0} s|{0} सेकंड दुश्मनों की दिशा और दूरी|显示敌人方向和距离{0}秒",
  'sig_phoenix': "פיניקס|Phoenix|فينيكس|Феникс|Fénix|Phénix|Phönix|Fênix|फीनिक्स|凤凰",
  'sig_storm': "סטורם|Storm|العاصفة|Шторм|Tormenta|Tempête|Sturm|Tempestade|तूफ़ान|风暴",
  'sig_void': "ווייד|Void|الفراغ|Бездна|Vacío|Néant|Leere|Vácuo|शून्य|虚空",
  'sd_phoenix': "כל ירייה משאירה שובל אש. מי שנופל נעלם בכנפי להבה|Every shot leaves a trail of fire. Whoever falls goes up in wings of flame|كل طلقة تترك أثراً من نار، ومن يسقط يختفي بين أجنحة اللهب|Каждый выстрел оставляет огненный след, а павший исчезает в крыльях пламени|Cada disparo deja una estela de fuego. Quien cae arde entre alas de llamas|Chaque tir laisse une traînée de feu. Qui tombe disparaît dans des ailes de flammes|Jeder Schuss zieht eine Feuerspur. Wer fällt, vergeht in Flammenflügeln|Cada tiro deixa um rastro de fogo. Quem cai some em asas de chamas|हर गोली आग की लकीर छोड़ती है, गिरने वाला लपटों के पंखों में खो जाता है|每一枪都留下火焰轨迹，倒下者消失在烈焰之翼中",
  'sd_storm': "יורה ברק. מי שנופל חוטף מכת ברק מהשמיים|Fires lightning. Whoever falls is struck from the sky|يطلق البرق، ومن يسقط تضربه صاعقة من السماء|Стреляет молнией, а павшего бьёт разряд с неба|Dispara rayos. A quien cae le golpea un rayo del cielo|Tire la foudre. Qui tombe est frappé depuis le ciel|Schießt Blitze. Wer fällt, wird vom Himmel getroffen|Dispara raios. Quem cai é atingido do céu|बिजली दागता है, गिरने वाले पर आसमान से वज्र|发射闪电，倒下者遭天雷击中",
  'sd_void': "קרן שבולעת אור. מי שנופל נשאב לחור שחור|A beam that swallows light. Whoever falls is pulled into a black hole|شعاع يبتلع الضوء، ومن يسقط يبتلعه ثقب أسود|Луч поглощает свет, а павшего затягивает чёрная дыра|Un rayo que traga la luz. Quien cae es absorbido por un agujero negro|Un rayon qui avale la lumière. Qui tombe est aspiré par un trou noir|Ein Strahl, der Licht schluckt. Wer fällt, wird in ein schwarzes Loch gezogen|Um raio que engole a luz. Quem cai é sugado por um buraco negro|रोशनी निगलती किरण, गिरने वाला ब्लैक होल में समा जाता है|吞噬光线的光束，倒下者被吸入黑洞",
  'fx_smoke': "{0} זרק עליך עשן|{0} smoked you|{0} ألقى عليك دخاناً|{0}: дым на вас|{0} te lanzó humo|{0} t'a enfumé|{0} hat dich eingenebelt|{0} jogou fumaça em você|{0} ने आप पर धुआँ फेंका|{0}向你投了烟雾弹",
  'fx_flash': "{0} סנוור אותך|{0} blinded you|{0} أعماك|{0} ослепляет вас|{0} te cegó|{0} t'a aveuglé|{0} hat dich geblendet|{0} cegou você|{0} ने आपको अंधा किया|{0}闪瞎了你",
  'fx_emp': "{0} שיבש לך את המערכות|{0} jammed your gear|{0} عطّل أجهزتك|{0} глушит вашу технику|{0} bloqueó tu equipo|{0} a brouillé ton matériel|{0} hat deine Technik gestört|{0} bloqueou seu equipamento|{0} ने आपका सिस्टम जाम किया|{0}干扰了你的设备",
  'fx_jam': "משובש! אי אפשר לטעון|JAMMED! No reload|معطّل! لا تلقيم|ПОМЕХИ! Нет перезарядки|¡BLOQUEADO! Sin recarga|BROUILLÉ ! Pas de recharge|GESTÖRT! Kein Nachladen|BLOQUEADO! Sem recarga|जाम! रीलोड नहीं|受到干扰！无法换弹",
  'gear_got': "תפסת את {0}|Got {0}|أصبت {0}|{0}: попадание|Alcanzaste a {0}|{0} touché|{0} erwischt|Pegou {0}|{0} फँसा|命中{0}",
  'gear_limit': "אפשר להשתמש ב-{0} פריטים בכל חיים|{0} items per life|{0} أدوات لكل حياة|{0} предмета за жизнь|{0} objetos por vida|{0} objets par vie|{0} Items pro Leben|{0} itens por vida|हर जीवन में {0} आइटम|每条命可用{0}件道具",
  'gear_wave': "אפשר להשתמש ב-{0} פריטים בכל גל|{0} items per wave|{0} أدوات لكل موجة|{0} предмета за волну|{0} objetos por oleada|{0} objets par vague|{0} Items pro Welle|{0} itens por onda|हर वेव में {0} आइटम|每波可用{0}件道具",
  'season_n': "עונה {0}|SEASON {0}|الموسم {0}|СЕЗОН {0}|TEMPORADA {0}|SAISON {0}|SAISON {0}|TEMPORADA {0}|सीज़न {0}|第{0}赛季",
  'season_off': "העונה הסתיימה. חדשה בקרוב|Season over. A new one soon|انتهى الموسم. الجديد قريبًا|Сезон окончен. Скоро новый|Temporada terminada. Pronto otra|Saison finie. Bientôt la suite|Saison vorbei. Bald eine neue|Temporada encerrada. Outra em breve|सीज़न खत्म। नया जल्द|赛季结束，新赛季即将到来",
  'rewards': "פרסים|REWARDS|الجوائز|НАГРАДЫ|PREMIOS|RÉCOMPENSES|PREISE|PRÊMIOS|इनाम|奖励",
  'missions': "משימות|MISSIONS|المهام|ЗАДАНИЯ|MISIONES|MISSIONS|MISSIONEN|MISSÕES|मिशन|任务",
  'daily_m': "משימות היום|TODAY|مهام اليوم|СЕГОДНЯ|HOY|AUJOURD'HUI|HEUTE|HOJE|आज|今日任务",
  'weekly_m': "משימות השבוע|THIS WEEK|مهام الأسبوع|НА НЕДЕЛЮ|ESTA SEMANA|CETTE SEMAINE|DIESE WOCHE|ESTA SEMANA|इस हफ़्ते|本周任务",
  'xp_left': "עוד {0} XP לרמה {1}|{0} XP to level {1}|{0} XP للمستوى {1}|{0} XP до уровня {1}|{0} XP para el nivel {1}|{0} XP avant le niveau {1}|{0} XP bis Stufe {1}|{0} XP para o nível {1}|लेवल {1} तक {0} XP|距{1}级还差{0} XP",
  'top_level': "הגעת לרמה הגבוהה ביותר|Top level reached|وصلت لأعلى مستوى|Высший уровень достигнут|Nivel máximo alcanzado|Niveau maximum atteint|Höchste Stufe erreicht|Nível máximo alcançado|सबसे ऊँचा लेवल|已达最高等级",
  'take': "לקחת|TAKE|استلم|ЗАБРАТЬ|TOMAR|PRENDRE|NEHMEN|PEGAR|लें|领取",
  'take_all': "לקחת הכול|TAKE ALL|استلم الكل|ЗАБРАТЬ ВСЁ|TOMAR TODO|TOUT PRENDRE|ALLES NEHMEN|PEGAR TUDO|सब लें|全部领取",
  'you_got': "קיבלת: {0}|You got: {0}|حصلت على: {0}|Получено: {0}|Recibiste: {0}|Tu as reçu : {0}|Erhalten: {0}|Você ganhou: {0}|मिला: {0}|获得：{0}",
  'premium': "פרימיום|PREMIUM|بريميوم|ПРЕМИУМ|PREMIUM|PREMIUM|PREMIUM|PREMIUM|प्रीमियम|高级版",
  'get_premium': "לפתוח פרימיום|GET PREMIUM|افتح بريميوم|ОТКРЫТЬ ПРЕМИУМ|ABRIR PREMIUM|OUVRIR PREMIUM|PREMIUM ÖFFNEN|ABRIR PREMIUM|प्रीमियम खोलें|开通高级版",
  'premium_on': "הפרימיום פתוח|PREMIUM IS ON|بريميوم مفتوح|ПРЕМИУМ ОТКРЫТ|PREMIUM ACTIVO|PREMIUM ACTIF|PREMIUM AKTIV|PREMIUM ATIVO|प्रीमियम चालू|高级版已开通",
  'accept': "קבל|COLLECT|استلام|ПОЛУЧИТЬ|RECIBIR|RÉCUPÉRER|ANNEHMEN|RECEBER|प्राप्त करें|收下",
  'you_got_it': "קיבלת!|YOU GOT IT!|حصلت عليها!|ПОЛУЧЕНО!|¡CONSEGUIDO!|OBTENU !|ERHALTEN!|CONSEGUIU!|मिल गया!|恭喜获得！",
  'premium_need': "פרס פרימיום|Premium reward|جائزة بريميوم|Премиум-награда|Premio premium|Récompense premium|Premium-Preis|Prêmio premium|प्रीमियम इनाम|高级版奖励",
  'premium_info': "משלמים פעם אחת לכל העונה. כל פרס ברמה שכבר עברת נפתח מיד.|Pay once for the whole season. Every reward you already reached opens at once.|ادفع مرة واحدة للموسم كله. كل جائزة وصلت إليها تُفتح فورًا.|Один платёж на весь сезон. Все уже достигнутые награды откроются сразу.|Paga una vez por toda la temporada. Todo lo ya alcanzado se abre al instante.|Un seul paiement pour la saison. Tout ce que tu as atteint s'ouvre aussitôt.|Einmal zahlen für die ganze Saison. Alles schon Erreichte öffnet sich sofort.|Pague uma vez pela temporada toda. Tudo que já alcançou abre na hora.|पूरे सीज़न के लिए एक बार भुगतान। पहुँचे हुए सारे इनाम तुरंत खुलेंगे।|整个赛季只需付费一次，已达等级的奖励立即解锁。",
  'premium_more': "{0} פרסים בסך הכול, {1} מהם כבר מחכים לך|{0} rewards in all, {1} already waiting for you|{0} جائزة إجمالًا، {1} بانتظارك الآن|Всего наград: {0}, уже ждут: {1}|{0} premios en total, {1} ya te esperan|{0} récompenses au total, {1} t'attendent déjà|{0} Preise insgesamt, {1} warten schon|{0} prêmios no total, {1} já esperam por você|कुल {0} इनाम, {1} अभी तैयार|共{0}个奖励，其中{1}个已可领取",
  'opens_at': "נפתח ברמה {0}|Opens at level {0}|يُفتح في المستوى {0}|Откроется на уровне {0}|Se abre en el nivel {0}|S'ouvre au niveau {0}|Öffnet sich auf Stufe {0}|Abre no nível {0}|लेवल {0} पर खुलेगा|{0}级解锁",
  'in_season': "רק בפס העונה|SEASON PASS ONLY|في بطاقة الموسم فقط|ТОЛЬКО В СЕЗОНЕ|SOLO EN EL PASE|PASSE DE SAISON|NUR IM SAISONPASS|SÓ NO PASSE|सिर्फ़ सीज़न पास में|仅限赛季通行证",
  'free_up': "שדרוג ל-{0}|{0} upgrade|ترقية {0}|Улучшение {0}|Mejora de {0}|Amélioration {0}|{0}-Upgrade|Melhoria de {0}|{0} अपग्रेड|{0}升级",
  'frame_acid': "מסגרת חומצה|Acid frame|إطار الحمض|Кислотная рамка|Marco ácido|Cadre acide|Säure-Rahmen|Moldura ácida|एसिड फ़्रेम|酸液边框",
  'frame_gold': "מסגרת זהב|Gold frame|إطار ذهبي|Золотая рамка|Marco dorado|Cadre doré|Goldrahmen|Moldura dourada|गोल्ड फ़्रेम|黄金边框",
  'win_venom': "ניצחון רעיל|Toxic victory|نصر سام|Токсичная победа|Victoria tóxica|Victoire toxique|Giftiger Sieg|Vitória tóxica|टॉक्सिक जीत|剧毒庆祝",
  'my_style': "מסגרת וחגיגת ניצחון|Frame and victory|الإطار والاحتفال|Рамка и победа|Marco y victoria|Cadre et victoire|Rahmen und Sieg|Moldura e vitória|फ़्रेम और जीत|边框与胜利庆祝",
  'lime': "ליים|Lime|ليموني|Лаймовый|Lima|Citron vert|Limette|Limão|नींबू हरा|青柠",
  'pink': "ורוד|Pink|وردي|Розовый|Rosa|Rose|Pink|Rosa|गुलाबी|粉色",
  'sig_venom': "ונום|Venom|السم|Веном|Veneno|Venin|Gift|Veneno|वेनम|毒液",
  'sd_venom': "רובה ציד עם חומצה בוערת. מי שנופל מתמוסס בענן ירוק.|A shotgun that spits burning acid. Whoever falls melts in a green cloud.|بندقية تقذف حمضًا حارقًا. من يسقط يذوب في سحابة خضراء.|Дробовик, плюющий кислотой. Поверженный тает в зелёном облаке.|Escopeta que escupe ácido. Quien cae se derrite en una nube verde.|Un fusil qui crache de l'acide. Qui tombe fond dans un nuage vert.|Eine Flinte, die Säure spuckt. Wer fällt, zergeht in grünem Nebel.|Escopeta que cospe ácido. Quem cai derrete numa nuvem verde.|तेज़ाब उगलती शॉटगन। गिरने वाला हरे बादल में घुल जाता है।|喷射灼热酸液的霰弹枪，倒下者在绿雾中溶解。",
  'm_solo': "להפיל {0} אויבים באימון|Take down {0} training enemies|أسقط {0} أعداء في التدريب|Сбей {0} врагов в тренировке|Derriba {0} enemigos en el entrenamiento|Abats {0} ennemis à l'entraînement|Schalte {0} Gegner im Training aus|Derrube {0} inimigos no treino|ट्रेनिंग में {0} दुश्मन गिराएँ|训练中击倒{0}个敌人",
  'm_head': "{0} פגיעות ראש|{0} headshots|{0} إصابات في الرأس|{0} попаданий в голову|{0} tiros a la cabeza|{0} tirs à la tête|{0} Kopftreffer|{0} tiros na cabeça|{0} हेडशॉट|{0}次爆头",
  'm_wave': "להגיע לגל {0} באימון|Reach wave {0} in training|صل إلى الموجة {0} في التدريب|Дойди до волны {0}|Llega a la oleada {0}|Atteins la vague {0}|Erreiche Welle {0}|Chegue à onda {0}|वेव {0} तक पहुँचें|训练中到达第{0}波",
  'm_gear': "להשתמש ב-{0} פריטי ציוד|Use {0} items|استخدم {0} أدوات|Используй предметы: {0}|Usa {0} objetos|Utilise {0} objets|Benutze {0} Items|Use {0} itens|{0} आइटम इस्तेमाल करें|使用{0}件道具",
  'm_match': "לשחק {0} משחקים מול אנשים|Play {0} matches against people|العب {0} مباريات ضد لاعبين|Сыграй матчей с людьми: {0}|Juega {0} partidas contra gente|Joue {0} matchs contre des joueurs|Spiele {0} Matches gegen Menschen|Jogue {0} partidas contra pessoas|लोगों के ख़िलाफ़ {0} मैच खेलें|与真人对战{0}场",
  'm_hit': "{0} פגיעות בשחקנים|Hit players {0} times|أصب اللاعبين {0} مرة|Попади в игроков {0} раз|Acierta {0} veces a jugadores|Touche des joueurs {0} fois|Triff Spieler {0}-mal|Acerte jogadores {0} vezes|खिलाड़ियों को {0} बार मारें|命中玩家{0}次",
  'm_win1': "לנצח במשחק אחד|Win a match|اربح مباراة|Выиграй матч|Gana una partida|Gagne un match|Gewinne ein Match|Vença uma partida|एक मैच जीतें|赢得一场比赛",
  'm_win': "לנצח {0} משחקים|Win {0} matches|اربح {0} مباريات|Выиграй матчей: {0}|Gana {0} partidas|Gagne {0} matchs|Gewinne {0} Matches|Vença {0} partidas|{0} मैच जीतें|赢得{0}场比赛",
  'only_hp': "עובד רק במצב חיים ונזק|Only in Health & Damage mode|فقط في وضع الصحة والضرر|Только в режиме «Здоровье и урон»|Solo en el modo Vida y daño|Seulement en mode Vie et dégâts|Nur im Modus Leben & Schaden|Só no modo Vida e dano|सिर्फ़ हेल्थ और नुकसान मोड में|仅限生命与伤害模式",
  'hp_full': "החיים שלך מלאים|Your health is full|صحتك كاملة|Здоровье полное|Tu vida está completa|Ta vie est pleine|Dein Leben ist voll|Sua vida está cheia|हेल्थ पूरी है|生命值已满",
  'no_gps': "אין עדיין מיקום. הפעילו GPS|No location yet. Turn on GPS|لا يوجد موقع بعد. فعّل GPS|Нет геопозиции. Включите GPS|Aún sin ubicación. Activa el GPS|Pas encore de position. Active le GPS|Noch kein Standort. GPS einschalten|Sem localização ainda. Ligue o GPS|अभी लोकेशन नहीं। GPS चालू करें|尚无定位，请打开GPS",
  'sec_deals': "מבצעים|DEALS|عروض|АКЦИИ|OFERTAS|OFFRES|ANGEBOTE|OFERTAS|ऑफ़र|优惠",
  'sec_gear': "ציוד קרבי|GEAR|العتاد|СНАРЯЖЕНИЕ|EQUIPO|ÉQUIPEMENT|AUSRÜSTUNG|EQUIPAMENTO|गियर|装备",
  'sec_guns': "נשקי חתימה|SIGNATURE GUNS|أسلحة مميزة|ЛЕГЕНДАРНОЕ|ARMAS ÚNICAS|ARMES UNIQUES|SIGNATUR-WAFFEN|ARMAS ÚNICAS|सिग्नेचर गन|传奇武器",
  'sec_style': "צבעי לייזר|LASERS|ألوان الليزر|ЛАЗЕРЫ|LÁSERES|LASERS|LASER|LASERS|लेज़र|激光",
  'sec_coins': "מטבעות|COINS|عملات|МОНЕТЫ|MONEDAS|PIÈCES|MÜNZEN|MOEDAS|सिक्के|金币",
  'starter': "חבילת פתיחה|Starter pack|حزمة البداية|Стартовый набор|Pack inicial|Pack de départ|Starterpaket|Pacote inicial|स्टार्टर पैक|新手礼包",
  'once': "פעם אחת בלבד|One time only|مرة واحدة فقط|Только один раз|Solo una vez|Une seule fois|Nur einmal|Só uma vez|सिर्फ़ एक बार|限购一次",
  'week_deal': "מבצע השבוע|Deal of the week|عرض الأسبوع|Предложение недели|Oferta de la semana|Offre de la semaine|Angebot der Woche|Oferta da semana|हफ़्ते का ऑफ़र|本周特惠",
  'have_n': "יש לך {0}|You have {0}|لديك {0}|У вас: {0}|Tienes {0}|Tu en as {0}|Du hast {0}|Você tem {0}|आपके पास {0}|拥有{0}",
  'week_free': "מטבעות ממשחקים השבוע: {0}/{1}|Coins from playing this week: {0}/{1}|عملات اللعب هذا الأسبوع: {0}/{1}|Монеты за игры на этой неделе: {0}/{1}|Monedas por jugar esta semana: {0}/{1}|Pièces gagnées en jouant cette semaine : {0}/{1}|Münzen fürs Spielen diese Woche: {0}/{1}|Moedas por jogar esta semana: {0}/{1}|इस हफ़्ते खेलने के सिक्के: {0}/{1}|本周游戏所得金币：{0}/{1}",
  'try_free': "לנסות בחינם|TRY FREE|جرّب مجاناً|ПОПРОБОВАТЬ|PROBAR GRATIS|ESSAI GRATUIT|GRATIS TESTEN|TESTAR GRÁTIS|मुफ़्त आज़माएँ|免费试用",
  'equip': "לקחת לקרב|EQUIP|جهّز|ВЗЯТЬ|EQUIPAR|ÉQUIPER|AUSRÜSTEN|EQUIPAR|लगाएँ|装备上阵",
  'equipped': "ביד שלך|EQUIPPED|مجهّز|В РУКАХ|EQUIPADA|ÉQUIPÉE|AUSGERÜSTET|EQUIPADA|लगी हुई|已装备",
  'level_n': "רמה {0}|LEVEL {0}|المستوى {0}|УРОВЕНЬ {0}|NIVEL {0}|NIVEAU {0}|STUFE {0}|NÍVEL {0}|लेवल {0}|{0}级",
  'upgrade': "שדרוג|UPGRADE|ترقية|УЛУЧШИТЬ|MEJORAR|AMÉLIORER|AUFRÜSTEN|MELHORAR|अपग्रेड|升级",
  'upgraded': "{0} שודרג לרמה {1}|{0} is now level {1}|{0} الآن في المستوى {1}|{0}: уровень {1}|{0} subió al nivel {1}|{0} passe au niveau {1}|{0} ist jetzt Stufe {1}|{0} agora é nível {1}|{0} अब लेवल {1}|{0}升至{1}级",
  'perk_reload': "טעינה מהירה ב-{0}%|{0}% faster reload|تلقيم أسرع بنسبة {0}%|Перезарядка быстрее на {0}%|Recarga {0}% más rápida|Rechargement {0} % plus rapide|{0} % schneller nachladen|Recarga {0}% mais rápida|{0}% तेज़ रीलोड|换弹快{0}%",
  'perk_steady': "דיוק גבוה ב-{0}%|{0}% steadier|دقة أعلى بنسبة {0}%|Точность выше на {0}%|{0}% más precisa|{0} % plus précise|{0} % ruhiger|{0}% mais precisa|{0}% ज़्यादा सटीक|精准度提高{0}%",
  'perk_mag': "עוד {0} במחסנית|+{0} rounds|+{0} طلقات|+{0} в магазине|+{0} balas|+{0} munitions|+{0} Schuss|+{0} balas|+{0} गोलियाँ|弹匣+{0}",
  'seen_by_all': "כל מי שבמשחק רואה ושומע את זה|Everyone in the match sees and hears it|الجميع في المباراة يراه ويسمعه|Это видят и слышат все в матче|Todos en la partida lo ven y lo oyen|Tout le monde dans le match le voit et l'entend|Alle im Match sehen und hören es|Todos na partida veem e ouvem|मैच में सब इसे देखते और सुनते हैं|全场玩家都能看到和听到",
  'bought': "נוסף לתיק: {0}|Added to your bag: {0}|أُضيف إلى حقيبتك: {0}|В рюкзаке: {0}|En tu mochila: {0}|Ajouté à ton sac : {0}|In deinem Rucksack: {0}|Na sua mochila: {0}|बैग में जोड़ा: {0}|已放入背包：{0}",
};
