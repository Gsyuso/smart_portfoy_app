import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'package:flutter/services.dart';
import 'notification_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Trafik Polisi: Nereden giriş yapılıyor?
  if (kIsWeb) {
    // 🔥 Chrome (Web) isek bu ayarları kullan
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: "AIzaSyCMxHGvp7AdOAdqKrdVopeGdjwlO8QoVV4",
        authDomain: "smart-portfoy.firebaseapp.com",
        projectId: "smart-portfoy",
        storageBucket: "smart-portfoy.firebasestorage.app",
        messagingSenderId: "64757924972",
        appId: "1:64757924972:web:809f13acaff29e52e8c449",
        measurementId: "G-2Q9VGQB5QZ",
      ),
    );
  } else {
    // 🔥 Android isek JSON dosyasını otomatik okur, option yazmaya gerek yok!
    await Firebase.initializeApp();
  }

  runApp(const SmartPortfoy());
}

// ============================================================================
// 🔥 GLOBAL DEĞİŞKENLER VE MOTORLAR 🔥
// ============================================================================
final ValueNotifier<bool> isDarkModeNotifier = ValueNotifier(false);
final ValueNotifier<Map<String, bool>> aktifAlarmlarNotifier = ValueNotifier({});

void baslatAlarmDinleyici() {
  FirebaseFirestore.instance.collection('portfoyum').where('userId', isEqualTo: FirebaseAuth.instance.currentUser?.uid).snapshots().listen((snap) {
    Map<String, bool> alarmlarMap = {};
    for(var doc in snap.docs) {
      var data = doc.data();
      List<dynamic> alarmlar = data['alarmlar'] ?? [];
      if (alarmlar.isNotEmpty || (data['hedefFiyat'] != null && data['alarmCaldi'] == false)) {
        alarmlarMap[data['kod'].toString().toUpperCase()] = true;
      }
    }
    aktifAlarmlarNotifier.value = alarmlarMap;
  });
}

void genelAlarmModalAc(BuildContext context, String kod, double guncelFiyat) async {
  var snapshot = await FirebaseFirestore.instance.collection('portfoyum').where('kod', isEqualTo: kod).where('userId', isEqualTo: FirebaseAuth.instance.currentUser?.uid).get();
  String? docId;
  bool isExisting = snapshot.docs.isNotEmpty;
  Map<String, dynamic>? data;
  List<dynamic> mevcutAlarmlar = [];

  if (isExisting) {
    docId = snapshot.docs.first.id;
    data = snapshot.docs.first.data() as Map<String, dynamic>;
    mevcutAlarmlar = data['alarmlar'] != null ? List.from(data['alarmlar']) : [];

    if (data['hedefFiyat'] != null && data['alarmCaldi'] == false) {
      double eskiHedef = double.tryParse(data['hedefFiyat'].toString()) ?? 0;
      mevcutAlarmlar.add({'fiyat': eskiHedef, 'tip': eskiHedef > guncelFiyat ? 'yukselis' : 'dusus'});
      await FirebaseFirestore.instance.collection('portfoyum').doc(docId).update({'hedefFiyat': FieldValue.delete(), 'alarmCaldi': FieldValue.delete(), 'alarmlar': mevcutAlarmlar});
    }
  }

  TextEditingController yeniAlarmC = TextEditingController();

  showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
            builder: (context, setStateModal) {
              return AlertDialog(
                title: Text("$kod Alarmları", style: const TextStyle(fontWeight: FontWeight.bold)),
                content: SizedBox(
                  width: double.maxFinite,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Güncel Fiyat: ₺${guncelFiyat.toStringAsFixed(2)}", style: const TextStyle(color: Colors.grey)),
                      const SizedBox(height: 15),

                      if (mevcutAlarmlar.isEmpty)
                        const Padding(padding: EdgeInsets.only(bottom: 15), child: Text("Kurulu alarm bulunmuyor.", style: TextStyle(color: Colors.orange))),

                      if (mevcutAlarmlar.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 150),
                          child: ListView.builder(
                              shrinkWrap: true,
                              itemCount: mevcutAlarmlar.length,
                              itemBuilder: (context, i) {
                                var alarm = mevcutAlarmlar[i];
                                bool isYukselis = alarm['tip'] == 'yukselis';
                                return Card(
                                  elevation: 0,
                                  color: isYukselis ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(isYukselis ? Icons.trending_up : Icons.trending_down, color: isYukselis ? Colors.green : Colors.red),
                                    title: Text("₺${alarm['fiyat']}", style: const TextStyle(fontWeight: FontWeight.bold)),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.delete, color: Colors.grey, size: 20),
                                      onPressed: () async {
                                        setStateModal(() => mevcutAlarmlar.removeAt(i));
                                        if (isExisting) await FirebaseFirestore.instance.collection('portfoyum').doc(docId!).update({'alarmlar': mevcutAlarmlar});

                                        if (mevcutAlarmlar.isEmpty && data != null && data!['adet'] == "0 Adet") {
                                          await FirebaseFirestore.instance.collection('portfoyum').doc(docId!).delete();
                                          if(context.mounted) Navigator.pop(context);
                                        }
                                      },
                                    ),
                                  ),
                                );
                              }
                          ),
                        ),

                      const Divider(),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: yeniAlarmC,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: "Yeni Hedef Fiyat", prefixIcon: Icon(Icons.add_alert, size: 20)),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle, color: Colors.indigoAccent, size: 35),
                            onPressed: () async {
                              if (yeniAlarmC.text.isNotEmpty) {
                                double girilenFiyat = double.tryParse(yeniAlarmC.text.replaceAll(',', '.')) ?? 0;
                                if (girilenFiyat > 0) {
                                  String tip = girilenFiyat >= guncelFiyat ? 'yukselis' : 'dusus';

                                  setStateModal(() {
                                    mevcutAlarmlar.add({'fiyat': girilenFiyat, 'tip': tip});
                                    yeniAlarmC.clear();
                                  });

                                  if (isExisting) {
                                    await FirebaseFirestore.instance.collection('portfoyum').doc(docId!).update({'alarmlar': mevcutAlarmlar});
                                  } else {
                                    var docRef = await FirebaseFirestore.instance.collection('portfoyum').add({
                                      "userId": FirebaseAuth.instance.currentUser!.uid, // 🔥 EKLENEN KİMLİK KARTI
                                      "kod": kod, "adet": "0 Adet", "maliyet": 0.0, "fiyat": guncelFiyat.toString(),
                                      "oran": "%0.00", "isPositive": true, "alarmlar": mevcutAlarmlar
                                    });
                                    isExisting = true;
                                    docId = docRef.id;
                                    data = {"adet": "0 Adet"};
                                  }
                                }
                              }
                            },
                          )
                        ],
                      )
                    ],
                  ),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text("Kapat")),
                ],
              );
            }
        );
      }
  );
}

Widget alarmZili(BuildContext context, String kod, double guncelFiyat, {double size = 24, EdgeInsets padding = const EdgeInsets.all(8.0)}) {
  return ValueListenableBuilder<Map<String, bool>>(
      valueListenable: aktifAlarmlarNotifier,
      builder: (context, map, child) {
        bool varMi = map[kod] == true;
        return IconButton(
          padding: padding,
          constraints: const BoxConstraints(),
          icon: Icon(varMi ? Icons.notifications_active : Icons.notifications_none, color: varMi ? Colors.orange : Colors.grey, size: size),
          onPressed: () => genelAlarmModalAc(context, kod, guncelFiyat),
        );
      }
  );
}

final List<String> borsaHisseleriListesi = [
  'A1CAP', 'ACSEL', 'ADEL', 'ADESE', 'AEFES', 'AFYON', 'AGESA', 'AGHOL', 'AGYO', 'AHGAZ',
  'AKBNK', 'AKCNS', 'AKENR', 'AKFGY', 'AKFYE', 'AKGRT', 'AKMGY', 'AKSA', 'AKSEN', 'AKSGY',
  'ALARK', 'ALBRK', 'ALCAR', 'ALCTL', 'ALFAS', 'ALGYO', 'ALKA', 'ALKIM', 'ALMAD', 'ANELE',
  'ANGEN', 'ANHYT', 'ANSGR', 'ARASE', 'ARCEL', 'ARDYZ', 'ARENA', 'ARSAN', 'ARTMS', 'ARZUM',
  'ASELS', 'ASGYO', 'ASTOR', 'ASUZU', 'ATAGY', 'ATAKP', 'ATATP', 'ATEKS', 'AYDEM', 'AYEN',
  'AYES', 'AYGAZ', 'AZTEK', 'BAGFS', 'BAKAB', 'BALAT', 'BANVT', 'BARMA', 'BASGZ', 'BASZ',
  'BAYRK', 'BEAYO', 'BERA', 'BEYAZ', 'BFREN', 'BIENY', 'BIGCH', 'BIMAS', 'BINHO', 'BIOEN',
  'BIZIM', 'BJKAS', 'BLCYT', 'BMSCH', 'BMSTL', 'BNTAS', 'BOBET', 'BORLS', 'BOSSA', 'BRISA',
  'BRKO', 'BRKSN', 'BRKVY', 'BRLSM', 'BRMEN', 'BRSAN', 'BRYAT', 'BSOKE', 'BTCIM', 'BUCIM',
  'BURCE', 'BURVA', 'BVSAN', 'BYDNR', 'CANTE', 'CATES', 'CCOLA', 'CELHA', 'CEMAS', 'CEMTS',
  'CEOEM', 'CIMSA', 'CLEBI', 'CMBTN', 'CMENT', 'CONSE', 'CORND', 'COSMO', 'CRDFA', 'CRFSA',
  'CUSAN', 'CVKMD', 'CWENE', 'DAPGM', 'DARDL', 'DATAG', 'DOGUB', 'DOHOL', 'DOAS', 'DOCO',
  'DURDO', 'DYOBY', 'EBEBK', 'ECILC', 'ECZYT', 'EDATA', 'EGEEN', 'EGGUB', 'EGPRO', 'EGSER',
  'EKGYO', 'EKIZ', 'EKSUN', 'ELITE', 'EMKEL', 'ENERY', 'ENJSA', 'ENKAI', 'EPLAS', 'ERBOS',
  'EREGL', 'ERSU', 'ESCAR', 'ESCOM', 'ESEN', 'ETILR', 'EUHOL', 'EUKYO', 'EUPWR', 'EUREN',
  'EUYO', 'FADE', 'FENER', 'FLAP', 'FONET', 'FORMT', 'FRIGO', 'FROTO', 'FZLGY', 'GARAN',
  'GARFA', 'GEDIK', 'GEDZA', 'GENTS', 'GEREL', 'GESAN', 'GLBMD', 'GLCVY', 'GLRYH', 'GLYHO',
  'GMTAS', 'GOKNR', 'GOLTS', 'GOODY', 'GOZDE', 'GRNYO', 'GRSEL', 'GRTRK', 'GSDDE', 'GSDHO',
  'GSRAY', 'GUBRF', 'GWIND', 'HALKB', 'HATEK', 'HATSN', 'HDFGS', 'HEDEF', 'HEKTS', 'HKTM',
  'HLGYO', 'HTTBT', 'HUBVC', 'HUNER', 'HURGZ', 'ICBCT', 'IDEAS', 'IDGYO', 'IEYHO', 'IHAAS',
  'IHEVA', 'IHGZT', 'IHLAS', 'IHLGM', 'IHYAY', 'IMASM', 'INDES', 'INFO', 'INGRM', 'INTEM',
  'INVEO', 'INVES', 'IPEKE', 'ISBTR', 'ISCTR', 'ISDMR', 'ISFIN', 'ISGSY', 'ISGYO', 'ISKPL',
  'ISKUR', 'ISMEN', 'ISSEN', 'ISYAT', 'IZENR', 'IZFAS', 'IZINV', 'IZMDC', 'JANTS', 'KAPLM',
  'KAREL', 'KARSN', 'KARTN', 'KARYE', 'KATMR', 'KAYSE', 'KCAER', 'KCHOL', 'KENT', 'KERVN',
  'KERVT', 'KFEIN', 'KGYO', 'KIMMR', 'KLRHO', 'KLSER', 'KLSYN', 'KLNMA', 'KMPUR', 'KNFRT',
  'KONTR', 'KONYA', 'KOPOL', 'KORDS', 'KOZAA', 'KOZAL', 'KRDMA', 'KRDMB', 'KRDMD', 'KRGYO',
  'KRONT', 'KRPLS', 'KRSTL', 'KRTEK', 'KRVGD', 'KSTUR', 'KTLEV', 'KTSKR', 'KUTPO', 'KUVVA',
  'KYYAT', 'KZBGY', 'KZGYO', 'LIDER', 'LINK', 'LKMNH', 'LOGO', 'LRSHO', 'LUKSK', 'MAALT',
  'MACKO', 'MAGEN', 'MAKIM', 'MAKTK', 'MANAS', 'MARKA', 'MARTI', 'MAVI', 'MEDTR', 'MEGAP',
  'MEKAG', 'MERCN', 'MERIT', 'MERKO', 'METRO', 'METUR', 'MGROS', 'MIATK', 'MIPAZ', 'MOBTL',
  'MNDRS', 'MNDTR', 'MPARK', 'MRGYO', 'MRSHL', 'MSGYO', 'MTRKS', 'MTRYO', 'MUHLD', 'MZHLD',
  'NATEN', 'NETAS', 'NIBAS', 'NTGAZ', 'NTHOL', 'NUGYO', 'NUHCM', 'OBASE', 'ODAS', 'OFFICE',
  'ONCSM', 'ORCAY', 'ORGE', 'ORMA', 'OSMEN', 'OSTIM', 'OTKAR', 'OUAKY', 'OYAKC', 'OYAYO',
  'OYLUM', 'OYYAT', 'OZGYO', 'OZKGY', 'OZRDN', 'OZSUB', 'PAGYO', 'PAMEL', 'PANE', 'PARSN',
  'PASEU', 'PCILT', 'PEKGY', 'PENGD', 'PENTI', 'PETKM', 'PETUN', 'PGSUS', 'PINSU', 'PKART',
  'PKENT', 'PNLSN', 'PNSUT', 'POLHO', 'POLTK', 'PRDGS', 'PRKAB', 'PRKME', 'PRZMA', 'PSGYO',
  'PLTUR', 'QNBFL', 'QUAGR', 'RALYH', 'RAYSG', 'REEDR', 'RNPOL', 'RODRG', 'RTALB', 'RUBNS',
  'RYGYO', 'RYSAS', 'SAHOL', 'SAMAT', 'SANEL', 'SANFM', 'SANKO', 'SARKY', 'SASA', 'SAYAS',
  'SEKFK', 'SEKUR', 'SELEC', 'SELGD', 'SELVA', 'SEYKM', 'SILVR', 'SKBNK', 'SKTAS', 'SMART',
  'SMRTG', 'SNGYO', 'SNICA', 'SNKRN', 'SNPAM', 'SOKE', 'SOKM', 'SONME', 'SRVGY', 'SUMAS',
  'SUNTK', 'SURGY', 'SUWEN', 'TABGD', 'TARKM', 'TATEN', 'TATGD', 'TAVHL', 'TBORG', 'TCELL',
  'TDGYO', 'TEKTU', 'TERA', 'TETMT', 'TEZOL', 'TGSAS', 'THYAO', 'TKFEN', 'TKNSA', 'TLMAN',
  'TMPOL', 'TMSN', 'TOASO', 'TRCAS', 'TRGYO', 'TRILC', 'TSGYO', 'TSKB', 'TSPOR', 'TTKOM',
  'TTRAK', 'TUCLK', 'TUKAS', 'TUPRS', 'TUREX', 'TURGG', 'TURSG', 'UFUK', 'ULAS', 'ULKER',
  'ULUFA', 'ULUSE', 'ULUUN', 'UMPAS', 'UNLU', 'USAK', 'UZERB', 'VAKBN', 'VAKFN', 'VAKKO',
  'VANGD', 'VBTYZ', 'VERUS', 'VESBE', 'VESTL', 'VKFYO', 'VKGYO', 'VKING', 'WAVES', 'YAPRK',
  'YATAS', 'YAYLA', 'YBTAS', 'YEOTK', 'YESIL', 'YGGYO', 'YGYO', 'YKBNK', 'YKSLN', 'YONGA',
  'YUNSA', 'YYAPI', 'ZEDUR', 'ZOREN', 'ZRGYO'
];

String getParaBirimi(String kod) {
  kod = kod.toUpperCase();
  if (kod.contains("BİTCOİN") || kod.contains("BTC") || kod.contains("ONS") || kod.contains("BRENT") || kod == "GC=F" || kod == "SI=F" || kod == "BZ=F") return "\$";
  else if (kod.contains("BIST") || kod.contains("XU100") || kod.contains("XU030")) return "";
  return "₺";
}

String getTamAd(String kod) {
  kod = kod.toUpperCase();
  Map<String, String> adlar = {
    "BİTCOİN": "Bitcoin (BTC)", "ONS ALTIN": "Altın (Ons / USD)", "GR ALTIN": "Gram Altın (TRY)",
    "ONS GÜMÜŞ": "Gümüş (Ons / USD)", "GR GÜMÜŞ": "Gram Gümüş (TRY)", "BRENT": "Brent Petrol (USD)",
    "DOLAR": "Amerikan Doları (USD/TRY)", "EURO": "Avrupa Para Birimi (EUR/TRY)", "BIST 100": "Borsa İstanbul 100", "BIST 30": "Borsa İstanbul 30",
  };
  return adlar[kod] ?? "Borsa İstanbul Hisse Senedi";
}

Widget hisseLogosu(String kod, bool isPositive, {bool isUstBar = false}) {
  kod = kod.toUpperCase();
  Color temaRengi = isPositive ? Colors.green : Colors.red;
  Color arkaplan = isPositive ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1);
  double boyut = isUstBar ? 25 : 40;
  double ikonBoyutu = isUstBar ? 15 : 24;

  if (kod.contains("BİTCOİN") || kod.contains("BTC")) return CircleAvatar(radius: boyut/2, backgroundColor: Colors.orange.withOpacity(0.2), child: Icon(Icons.currency_bitcoin, color: Colors.orange, size: ikonBoyutu));
  if (kod.contains("ALTIN") || kod == "GC=F") return CircleAvatar(radius: boyut/2, backgroundColor: Colors.amber.withOpacity(0.2), child: Icon(Icons.monetization_on, color: Colors.amber, size: ikonBoyutu));
  if (kod.contains("GÜMÜŞ") || kod == "SI=F") return CircleAvatar(radius: boyut/2, backgroundColor: Colors.blueGrey.withOpacity(0.2), child: Icon(Icons.monetization_on, color: Colors.blueGrey, size: ikonBoyutu));
  if (kod.contains("BRENT") || kod == "BZ=F") return CircleAvatar(radius: boyut/2, backgroundColor: Colors.brown.withOpacity(0.2), child: Icon(Icons.oil_barrel, color: Colors.brown, size: ikonBoyutu));
  if (kod == "DOLAR" || kod == "TRY=X") return CircleAvatar(radius: boyut/2, backgroundColor: Colors.green.withOpacity(0.1), child: Icon(Icons.attach_money, color: Colors.green, size: ikonBoyutu));
  if (kod == "EURO" || kod == "EURTRY=X") return CircleAvatar(radius: boyut/2, backgroundColor: Colors.blue.withOpacity(0.1), child: Icon(Icons.euro, color: Colors.blue, size: ikonBoyutu));
  if (kod.contains("BIST") || kod.contains("XU100") || kod.contains("XU030")) return CircleAvatar(radius: boyut/2, backgroundColor: Colors.indigo.withOpacity(0.1), child: Icon(Icons.show_chart, color: Colors.indigo, size: ikonBoyutu));

  if (!isUstBar) {
    return ClipOval(
      child: Container(
        width: 40, height: 40, color: Colors.white,
        child: Image.network(
          "https://cdn.jsdelivr.net/gh/ahmeterenodaci/Istanbul-Stock-Exchange--BIST--including-symbols-and-logos/logos/$kod.png",
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            String harfler = kod.length >= 2 ? kod.substring(0, 2) : kod;
            return Container(color: arkaplan, child: Center(child: Text(harfler, style: TextStyle(fontWeight: FontWeight.bold, color: temaRengi))));
          },
        ),
      ),
    );
  } else {
    return CircleAvatar(radius: boyut/2, backgroundColor: Colors.indigo.withOpacity(0.1), child: Icon(Icons.shutter_speed, color: Colors.indigo, size: ikonBoyutu));
  }
}

// ============================================================================
// 🔥 AUTH WRAPPER VE LOGIN SİSTEMİ 🔥
// ============================================================================

class SmartPortfoy extends StatelessWidget {
  const SmartPortfoy({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
        valueListenable: isDarkModeNotifier,
        builder: (context, isDark, child) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo, brightness: Brightness.light, scaffoldBackgroundColor: const Color(0xFFF5F7FA)),
            darkTheme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo, brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF121212)),
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            // 🔥 BURAYI GÜNCELLE: Oturum kontrolü yapan kısım
            home: StreamBuilder<User?>(
              stream: FirebaseAuth.instance.authStateChanges(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Scaffold(body: Center(child: CircularProgressIndicator()));
                }
                if (snapshot.hasData) {
                  baslatAlarmDinleyici(); // Giriş varsa dinleyiciyi başlat
                  return const AnaSayfa();
                }
                return const GirisSayfasi();
              },
            ),
          );
        }
    );
  }
}

class GirisSayfasi extends StatefulWidget {
  const GirisSayfasi({super.key});
  @override
  State<GirisSayfasi> createState() => _GirisSayfasiState();
}

class _GirisSayfasiState extends State<GirisSayfasi> {
  final _emailC = TextEditingController();
  final _sifreC = TextEditingController();
  bool _sifreGizli = true;
  String _hataMesaji = "";
  bool _isProcessing = false;
  bool _kayitModu = false; // 🔥 Yeni ekledik: Kayıt ekranında mıyız?

  void _islemYap() async {
    if (_emailC.text.isEmpty || _sifreC.text.isEmpty) {
      setState(() => _hataMesaji = "Lütfen alanları doldurun!");
      return;
    }
    setState(() { _isProcessing = true; _hataMesaji = ""; });

    try {
      if (_kayitModu) {
        // 🔥 KAYIT OL
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
            email: _emailC.text.trim(), password: _sifreC.text.trim());
      } else {
        // 🔥 GİRİŞ YAP
        await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: _emailC.text.trim(), password: _sifreC.text.trim());
      }
    } on FirebaseAuthException catch (e) {
      setState(() {
        _isProcessing = false;
        _hataMesaji = "Hata: ${e.message}";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A237E),
      body: Center(
        child: _isProcessing
            ? const CircularProgressIndicator(color: Colors.white)
            : SingleChildScrollView(
          padding: const EdgeInsets.all(30),
          child: Column(
            children: [
              const Icon(Icons.account_balance, size: 80, color: Colors.white),
              const SizedBox(height: 20),
              Text(_kayitModu ? "Yeni Hesap Aç" : "Smart Portföy",
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white)),
              const SizedBox(height: 50),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(20)),
                child: Column(
                  children: [
                    if (_hataMesaji.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 15), child: Text(_hataMesaji, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold))),
                    TextField(controller: _emailC, decoration: const InputDecoration(labelText: "E-posta", prefixIcon: Icon(Icons.email))),
                    const SizedBox(height: 20),
                    TextField(controller: _sifreC, obscureText: _sifreGizli, decoration: const InputDecoration(labelText: "Şifre", prefixIcon: Icon(Icons.lock))),
                    const SizedBox(height: 30),
                    SizedBox(
                      width: double.infinity, height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1A237E)),
                        onPressed: _islemYap,
                        child: Text(_kayitModu ? "Kayıt Ol ve Başla" : "Giriş Yap", style: const TextStyle(color: Colors.white)),
                      ),
                    ),
                    const SizedBox(height: 15),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _kayitModu = !_kayitModu; // 🔥 Modu değiştiriyoruz
                          _hataMesaji = "";
                        });
                      },
                      child: Text(_kayitModu ? "Zaten hesabım var? Giriş Yap" : "Hesabın yok mu? Kayıt Ol",
                          style: const TextStyle(color: Colors.indigo, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 🔥 ANA SAYFA - TÜM FONKSİYONLAR KORUNMUŞTUR 🔥
// ============================================================================

class AnaSayfa extends StatefulWidget {
  const AnaSayfa({super.key});
  @override
  State<AnaSayfa> createState() => _AnaSayfaState();
}

class _AnaSayfaState extends State<AnaSayfa> {
  final CollectionReference _hisselerRef = FirebaseFirestore.instance.collection('portfoyum');
  final NotificationService _notificationService = NotificationService();

  Timer? _saniyeSayaci;
  int _kalanSaniye = 30;

  Map<String, Map<String, String>> piyasaVerileri = {
    "BIST 100": {"fiyat": "...", "oran": "...", "sembol": "XU100.IS"},
    "BIST 30": {"fiyat": "...", "oran": "...", "sembol": "XU030.IS"},
    "DOLAR": {"fiyat": "...", "oran": "...", "sembol": "TRY=X"},
    "EURO": {"fiyat": "...", "oran": "...", "sembol": "EURTRY=X"},
    "ONS ALTIN": {"fiyat": "...", "oran": "...", "sembol": "GC=F"},
    "GR ALTIN": {"fiyat": "...", "oran": "...", "sembol": "GC=F"},
    "ONS GÜMÜŞ": {"fiyat": "...", "oran": "...", "sembol": "SI=F"},
    "GR GÜMÜŞ": {"fiyat": "...", "oran": "...", "sembol": "SI=F"},
    "BRENT": {"fiyat": "...", "oran": "...", "sembol": "BZ=F"},
    "BİTCOİN": {"fiyat": "...", "oran": "...", "sembol": "BTC-USD"},
  };

  @override
  void initState() {
    super.initState();
    _notificationService.initNotification();
    WidgetsBinding.instance.addPostFrameCallback((_) => tumVerileriGuncelle(otomatikMi: true));
    _saniyeSayaci = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() { if (_kalanSaniye > 0) _kalanSaniye--; else { _kalanSaniye = 30; tumVerileriGuncelle(otomatikMi: true); } });
    });
  }

  @override
  void dispose() { _saniyeSayaci?.cancel(); super.dispose(); }

  Future<void> tumVerileriGuncelle({bool otomatikMi = false}) async {
    await ustBariCek();
    await fiyatlariGuncelle(otomatikMi: otomatikMi);
  }

  Future<void> ustBariCek() async {
    try {
      List<String> semboller = ['XU100.IS', 'XU030.IS', 'TRY=X', 'EURTRY=X', 'GC=F', 'SI=F', 'BTC-USD', 'BZ=F'];
      double usdPrice = 1.0;

      for (String sym in semboller) {
        final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/$sym?range=5d&interval=1d");
        final response = await http.get(url).timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final res = json.decode(response.body);
          final result = res['chart']['result'];

          if (result != null && result.isNotEmpty) {
            final meta = result[0]['meta'];
            double p = meta['regularMarketPrice']?.toDouble() ?? 0.0;
            double onceki = meta['previousClose']?.toDouble() ?? meta['chartPreviousClose']?.toDouble() ?? p;

            try {
              List<dynamic> closes = result[0]['indicators']['quote'][0]['close'];
              if (closes.length >= 2) {
                for (int i = closes.length - 2; i >= 0; i--) {
                  if (closes[i] != null) { onceki = closes[i].toDouble(); break; }
                }
              }
            } catch (e) {}

            double c = 0.0;
            if (onceki > 0) c = ((p - onceki) / onceki) * 100;
            String oranStr = "${c >= 0 ? '+' : ''}${c.toStringAsFixed(2)}%";

            if(mounted) {
              setState(() {
                if (sym == 'XU100.IS') { piyasaVerileri["BIST 100"]!["fiyat"] = p.toStringAsFixed(0); piyasaVerileri["BIST 100"]!["oran"] = oranStr; }
                else if (sym == 'XU030.IS') { piyasaVerileri["BIST 30"]!["fiyat"] = p.toStringAsFixed(0); piyasaVerileri["BIST 30"]!["oran"] = oranStr; }
                else if (sym == 'TRY=X') { usdPrice = p; piyasaVerileri["DOLAR"]!["fiyat"] = p.toStringAsFixed(2); piyasaVerileri["DOLAR"]!["oran"] = oranStr; }
                else if (sym == 'EURTRY=X') { piyasaVerileri["EURO"]!["fiyat"] = p.toStringAsFixed(2); piyasaVerileri["EURO"]!["oran"] = oranStr; }
                else if (sym == 'GC=F') {
                  piyasaVerileri["ONS ALTIN"]!["fiyat"] = p.toStringAsFixed(2); piyasaVerileri["ONS ALTIN"]!["oran"] = oranStr;
                  piyasaVerileri["GR ALTIN"]!["fiyat"] = ((p / 31.1035) * usdPrice).toStringAsFixed(2); piyasaVerileri["GR ALTIN"]!["oran"] = oranStr;
                } else if (sym == 'SI=F') {
                  piyasaVerileri["ONS GÜMÜŞ"]!["fiyat"] = p.toStringAsFixed(2); piyasaVerileri["ONS GÜMÜŞ"]!["oran"] = oranStr;
                  piyasaVerileri["GR GÜMÜŞ"]!["fiyat"] = ((p / 31.1035) * usdPrice).toStringAsFixed(2); piyasaVerileri["GR GÜMÜŞ"]!["oran"] = oranStr;
                } else if (sym == 'BTC-USD') { piyasaVerileri["BİTCOİN"]!["fiyat"] = p.toStringAsFixed(0); piyasaVerileri["BİTCOİN"]!["oran"] = oranStr; }
                else if (sym == 'BZ=F') { piyasaVerileri["BRENT"]!["fiyat"] = p.toStringAsFixed(2); piyasaVerileri["BRENT"]!["oran"] = oranStr; }
              });
            }
          }
        }
      }
    } catch (e) {}
  }

  Future<void> fiyatlariGuncelle({bool otomatikMi = false}) async {
    try {
       var snapshot = await FirebaseFirestore.instance.collection('portfoyum').where('userId', isEqualTo: FirebaseAuth.instance.currentUser?.uid).get();
      int guncellenenAdet = 0;

      for (var doc in snapshot.docs) {
        var data = doc.data() as Map<String, dynamic>;
        String kod = data['kod'].toString().toUpperCase();
        double yeniFiyat = 0.0;
        double degisim = 0.0;

        if (piyasaVerileri.containsKey(kod) && piyasaVerileri[kod]!["fiyat"] != "...") {
          yeniFiyat = double.tryParse(piyasaVerileri[kod]!["fiyat"]!.replaceAll(',', '')) ?? 0.0;
          String oranStr = piyasaVerileri[kod]!["oran"]!;
          degisim = double.tryParse(oranStr.replaceAll('%', '').replaceAll('+', '')) ?? 0.0;
          await _portfoyGuncelleVeAlarmKontrolEt(doc, kod, yeniFiyat, degisim, data);
          guncellenenAdet++;
          continue;
        }

        final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/$kod.IS?range=5d&interval=1d");
        final response = await http.get(url).timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final res = json.decode(response.body);
          final result = res['chart']['result'];

          if (result != null && result.isNotEmpty) {
            final meta = result[0]['meta'];
            yeniFiyat = meta['regularMarketPrice']?.toDouble() ?? 0.0;
            double oncekiKapanis = meta['previousClose']?.toDouble() ?? meta['chartPreviousClose']?.toDouble() ?? yeniFiyat;

            try {
              List<dynamic> closes = result[0]['indicators']['quote'][0]['close'];
              if (closes.length >= 2) {
                for (int i = closes.length - 2; i >= 0; i--) {
                  if (closes[i] != null) { oncekiKapanis = closes[i].toDouble(); break; }
                }
              }
            } catch (e) {}

            if (yeniFiyat > 0) {
              if (oncekiKapanis > 0) degisim = ((yeniFiyat - oncekiKapanis) / oncekiKapanis) * 100;
              await _portfoyGuncelleVeAlarmKontrolEt(doc, kod, yeniFiyat, degisim, data);
              guncellenenAdet++;
            }
          }
        }
      }

      if (mounted && !otomatikMi) {
        if (guncellenenAdet > 0) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Veriler güncellendi! 🚀"), backgroundColor: Colors.green));
      }
    } catch (e) {
      if (mounted && !otomatikMi) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Bağlantı Hatası!"), backgroundColor: Colors.red));
    }
  }

  Future<void> _portfoyGuncelleVeAlarmKontrolEt(QueryDocumentSnapshot doc, String kod, double yeniFiyat, double degisim, Map<String, dynamic> data) async {
    List<dynamic> alarmlar = data['alarmlar'] != null ? List.from(data['alarmlar']) : [];
    List<dynamic> kalanAlarmlar = List.from(alarmlar);
    bool alarmDegisikligi = false;

    for (var a in alarmlar) {
      double hFiyat = double.tryParse(a['fiyat'].toString()) ?? 0.0;
      String tip = a['tip'] ?? 'yukselis';
      bool caldi = false;

      if (tip == 'yukselis' && yeniFiyat >= hFiyat) caldi = true;
      if (tip == 'dusus' && yeniFiyat <= hFiyat) caldi = true;

      if (caldi) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("🚀 ALARM: $kod ₺$hFiyat hedefine ulaştı! (Güncel: $yeniFiyat)"), backgroundColor: tip == 'yukselis' ? Colors.green : Colors.redAccent, duration: const Duration(seconds: 5)),
          );
        }
        _notificationService.showNotification(title: '🚀 Hedef Fiyat Alarmı!', body: '$kod belirlediğin $hFiyat hedefine ulaştı!');
        kalanAlarmlar.remove(a);
        alarmDegisikligi = true;
      }
    }

    Map<String, dynamic> updateData = {
      'fiyat': yeniFiyat.toStringAsFixed(2),
      'oran': "${degisim >= 0 ? '+' : ''}${degisim.toStringAsFixed(2)}%",
      'isPositive': degisim >= 0
    };

    if (alarmDegisikligi) updateData['alarmlar'] = kalanAlarmlar;
    await doc.reference.update(updateData);
  }

  void _yeniHisseEkleModalAc() {
    showModalBottomSheet(
        context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
        builder: (context) {
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
            child: Container(
              decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor, borderRadius: const BorderRadius.vertical(top: Radius.circular(20))),
              padding: const EdgeInsets.all(20),
              child: const YeniHisseEkleFormu(),
            ),
          );
        }
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = isDarkModeNotifier.value;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Smart Portföy", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
        backgroundColor: isDark ? Colors.grey[900] : const Color(0xFF1A237E),
        centerTitle: true, elevation: 0,
        actions: [
          // 1. Karanlık / Aydınlık Mod Butonu
          IconButton(
              icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode, color: Colors.amberAccent),
              onPressed: () => isDarkModeNotifier.value = !isDarkModeNotifier.value
          ),

          // 2. Günün Yıldızları (Ateş İkonu)
          IconButton(
              icon: const Icon(Icons.local_fire_department, color: Colors.orangeAccent),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const GununYildizlariSayfasi()))
          ),

          // 3. Arama Butonu
          IconButton(
              icon: const Icon(Icons.search, color: Colors.white),
              onPressed: () => showSearch(context: context, delegate: HisseAramaDelegate())
          ),

          // 4. Yenileme Sayacı
          Center(child: Text("$_kalanSaniye sn", style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13))),

          // 5. Manuel Yenileme Butonu
          IconButton(
              icon: const Icon(Icons.refresh, color: Colors.white),
              onPressed: () { setState(() => _kalanSaniye = 30); tumVerileriGuncelle(otomatikMi: false); }
          ),

          // 6. Çıkış Yap
          IconButton(
              icon: const Icon(Icons.logout, color: Colors.white),
              onPressed: () => FirebaseAuth.instance.signOut()
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('portfoyum').where('userId', isEqualTo: FirebaseAuth.instance.currentUser?.uid).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

          final docs = snapshot.data!.docs.where((doc) {
            var d = doc.data() as Map<String, dynamic>;
            return d['adet'] != "0 Adet";
          }).toList();

          return Column(
            children: [
              Container(color: isDark ? Colors.grey[900] : const Color(0xFF1A237E), padding: const EdgeInsets.only(bottom: 10), child: _piyasaOzetiBar()),
              _toplamKart(docs, isDark),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 5), child: Align(alignment: Alignment.centerLeft, child: Text("Varlıklarım", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
              Expanded(
                child: ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    var data = docs[index].data() as Map<String, dynamic>;
                    String kod = data['kod'] ?? "Bilinmiyor";
                    String birim = getParaBirimi(kod);

                    double maliyet = data['maliyet'] != null ? double.tryParse(data['maliyet'].toString()) ?? 0 : double.tryParse(data['fiyat'].toString()) ?? 0;
                    double guncelFiyat = double.tryParse(data['fiyat'].toString()) ?? 0;
                    double adet = double.tryParse(data['adet'].toString().replaceAll(' Adet', '')) ?? 0;

                    double toplamMaliyet = maliyet * adet; double guncelDeger = guncelFiyat * adet;
                    double karZararTL = guncelDeger - toplamMaliyet; double karZararYuzde = toplamMaliyet > 0 ? (karZararTL / toplamMaliyet) * 100 : 0.0;
                    bool isPositiveDay = data['isPositive'] ?? true; bool isKZPositive = karZararTL >= 0;
                    Color kzRenk = isKZPositive ? Colors.green : Colors.red;

                    return Dismissible(
                      key: Key(docs[index].id), direction: DismissDirection.endToStart,
                      onDismissed: (direction) => FirebaseFirestore.instance.collection('portfoyum').doc(docs[index].id).delete(),
                      background: Container(color: Colors.red, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete, color: Colors.white)),
                      child: Card(
                        margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
                        child: ListTile(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => HisseDetaySayfasi(hisse: data))),
                          leading: hisseLogosu(kod, isPositiveDay),
                          title: Text(kod, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(getTamAd(kod), style: const TextStyle(fontSize: 12)), const SizedBox(height: 4),
                              Text("Mlyt: $birim${maliyet.toStringAsFixed(2)} • K/Z: ${isKZPositive ? '+' : ''}${karZararTL.toStringAsFixed(2)}$birim (%${karZararYuzde.toStringAsFixed(2)})", style: TextStyle(color: kzRenk, fontWeight: FontWeight.bold, fontSize: 12))
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              alarmZili(context, kod, guncelFiyat),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text("$birim${guncelFiyat.toStringAsFixed(2)}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                  Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: isPositiveDay ? Colors.green : Colors.red, borderRadius: BorderRadius.circular(4)), child: Text(data['oran'] ?? "%0.00", style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(backgroundColor: isDark ? Colors.indigoAccent : const Color(0xFF1A237E), onPressed: _yeniHisseEkleModalAc, child: const Icon(Icons.add, color: Colors.white)),
    );
  }

  Widget _piyasaOzetiBar() {
    return SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: piyasaVerileri.entries.map((e) => _piyasaKutu(e.key, e.value)).toList()));
  }

  Widget _piyasaKutu(String isim, Map<String, String> veri) {
    String fiyat = veri["fiyat"]!; String oran = veri["oran"]!; String sembol = veri["sembol"]!; bool isArtis = oran.contains('+'); String birim = getParaBirimi(isim);
    String temizFiyat = fiyat.replaceAll('\$', '').replaceAll('₺', '');
    double gFiyat = double.tryParse(temizFiyat.replaceAll(',', '')) ?? 0;

    return GestureDetector(
      onTap: () {
        if (fiyat == "...") return;
        Navigator.push(context, MaterialPageRoute(builder: (context) => HisseDetaySayfasi(hisse: {"kod": isim, "sembol": sembol, "fiyat": temizFiyat, "oran": oran, "isPositive": isArtis, "adet": "0", "maliyet": 0, "isPiyasa": true})));
      },
      child: Container(
        margin: const EdgeInsets.only(right: 10), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
        child: Column(
          children: [
            Row(children: [hisseLogosu(isim, isArtis, isUstBar: true), const SizedBox(width: 5), Text(isim, style: const TextStyle(color: Colors.white70, fontSize: 12)), alarmZili(context, isim, gFiyat, size: 16, padding: const EdgeInsets.only(left: 4))]),
            const SizedBox(height: 4), Text("$birim$temizFiyat", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)), Text(oran, style: TextStyle(color: isArtis ? Colors.greenAccent : Colors.redAccent, fontSize: 10)),
          ],
        ),
      ),
    );
  }

  Widget _toplamKart(List<QueryDocumentSnapshot> docs, bool isDark) {
    double toplamMaliyetGenel = 0; double toplamGuncelGenel = 0;
    for (var doc in docs) {
      var data = doc.data() as Map<String, dynamic>; String kod = data['kod']?.toString().toUpperCase() ?? "";
      if (getParaBirimi(kod) == "₺" && data['adet'] != "0 Adet") {
        double adet = double.tryParse(data['adet'].toString().replaceAll(' Adet', '')) ?? 0;
        double maliyet = data['maliyet'] != null ? double.tryParse(data['maliyet'].toString()) ?? 0 : double.tryParse(data['fiyat'].toString()) ?? 0;
        double guncel = double.tryParse(data['fiyat'].toString()) ?? 0;
        toplamMaliyetGenel += (adet * maliyet); toplamGuncelGenel += (adet * guncel);
      }
    }
    double genelKZTL = toplamGuncelGenel - toplamMaliyetGenel; double genelKZYuzde = toplamMaliyetGenel > 0 ? (genelKZTL / toplamMaliyetGenel) * 100 : 0.0;
    bool isGenelPozitif = genelKZTL >= 0;

    return Container(
      width: double.infinity, margin: const EdgeInsets.all(15), padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          gradient: LinearGradient(colors: isDark ? [Colors.grey[900]!, Colors.grey[800]!] : const [Color(0xFF1A237E), Color(0xFF3F51B5)]),
          borderRadius: BorderRadius.circular(20),
          boxShadow: isDark ? [] : [BoxShadow(color: Colors.grey.withOpacity(0.3), blurRadius: 8, spreadRadius: 2, offset: const Offset(0, 3))]
      ),
      child: Column(
          children: [
            const Text("Güncel Portföy Değeri", style: TextStyle(color: Colors.white70)), const SizedBox(height: 5),
            Text("₺${toplamGuncelGenel.toStringAsFixed(2)}", style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)), const SizedBox(height: 15),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: isDark ? Colors.black.withOpacity(0.4) : Colors.black.withOpacity(0.2), borderRadius: BorderRadius.circular(10)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Toplam Maliyet", style: TextStyle(color: Colors.white70, fontSize: 12)), Text("₺${toplamMaliyetGenel.toStringAsFixed(2)}", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))]),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [const Text("Genel Kar / Zarar", style: TextStyle(color: Colors.white70, fontSize: 12)), Text("${isGenelPozitif ? '+' : ''}₺${genelKZTL.toStringAsFixed(2)} (%${genelKZYuzde.toStringAsFixed(2)})", style: TextStyle(color: isGenelPozitif ? Colors.greenAccent : Colors.redAccent, fontWeight: FontWeight.bold))])
                ],
              ),
            )
          ]
      ),
    );
  }
}

class CanliAramaSatiri extends StatefulWidget {
  final String kod;
  const CanliAramaSatiri({super.key, required this.kod});
  @override State<CanliAramaSatiri> createState() => _CanliAramaSatiriState();
}

class _CanliAramaSatiriState extends State<CanliAramaSatiri> {
  String fiyat = "..."; String oran = "..."; bool isPositive = true;
  @override void initState() { super.initState(); _canliVeriCek(); }
  Future<void> _canliVeriCek() async {
    try {
      final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/${widget.kod}.IS?range=5d&interval=1d");
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final res = json.decode(response.body); final meta = res['chart']['result'][0]['meta'];
        double p = meta['regularMarketPrice']?.toDouble() ?? 0.0; double onceki = meta['previousClose']?.toDouble() ?? meta['chartPreviousClose']?.toDouble() ?? p;
        try { List<dynamic> closes = res['chart']['result'][0]['indicators']['quote'][0]['close']; if (closes.length >= 2) { for (int i = closes.length - 2; i >= 0; i--) { if (closes[i] != null) { onceki = closes[i].toDouble(); break; } } } } catch (e) {}
        double c = 0.0; if (onceki > 0) c = ((p - onceki) / onceki) * 100;
        if (mounted) setState(() { fiyat = p.toStringAsFixed(2); oran = "${c >= 0 ? '+' : ''}${c.toStringAsFixed(2)}%"; isPositive = c >= 0; });
      }
    } catch (e) {}
  }
  @override
  Widget build(BuildContext context) {
    String birim = getParaBirimi(widget.kod); double gFiyat = double.tryParse(fiyat) ?? 0.0;
    return ListTile(
      leading: hisseLogosu(widget.kod, isPositive), title: Text(widget.kod, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(getTamAd(widget.kod)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [alarmZili(context, widget.kod, gFiyat), Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Text(fiyat == "..." ? "..." : "$birim$fiyat", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)), if (oran != "...") Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: isPositive ? Colors.green : Colors.red, borderRadius: BorderRadius.circular(4)), child: Text(oran, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)))])]),
      onTap: () { Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => HisseDetaySayfasi(hisse: {"kod": widget.kod, "sembol": "${widget.kod}.IS", "fiyat": fiyat == "..." ? "Yükleniyor..." : fiyat, "oran": oran == "..." ? "%0.00" : oran, "isPositive": isPositive, "adet": "0", "maliyet": 0, "isPiyasa": true}))); },
    );
  }
}
// ============================================================================
// 🚀 SINIRSIZ, LOGOLU VE KİMLİK KARTLI KUSURSUZ ARAMA DELEGATE'İ 🚀
// ============================================================================
class HisseAramaDelegate extends SearchDelegate {
  @override
  String get searchFieldLabel => 'Hisse Ara (Örn: THYAO)';

  @override
  ThemeData appBarTheme(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.copyWith(
      inputDecorationTheme: const InputDecorationTheme(
        hintStyle: TextStyle(color: Colors.white54),
        border: InputBorder.none,
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () { if (query.isEmpty) { close(context, null); } else { query = ''; } }
      ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => close(context, null));
  }

  @override
  Widget buildResults(BuildContext context) => _listeOlustur(context);

  @override
  Widget buildSuggestions(BuildContext context) => _listeOlustur(context);

  Widget _listeOlustur(BuildContext context) {
    // 🔥 SINIRLAMA KALDIRILDI: Bütün hisseler serbest!
    List<String> sonuclar = borsaHisseleriListesi
        .where((hisse) => hisse.toLowerCase().contains(query.toLowerCase()))
        .toList();

    return ListView.builder(
      itemCount: sonuclar.length,
      itemBuilder: (context, index) {
        String kod = sonuclar[index];
        // 🚨 KRİTİK DÜZELTME: ValueKey(kod) eklendi!
        // Artık Flutter hiçbir hisseyi birbiriyle karıştırmayacak, KCHOL yazınca KCHOL açılacak!
        return AramaHisseSatiri(key: ValueKey(kod), kod: kod);
      },
    );
  }
}

// ============================================================================
class AramaHisseSatiri extends StatefulWidget {
  final String kod;
  const AramaHisseSatiri({super.key, required this.kod});

  @override
  State<AramaHisseSatiri> createState() => _AramaHisseSatiriState();
}

class _AramaHisseSatiriState extends State<AramaHisseSatiri> {
  String _fiyat = "---";
  String _oran = "%0.00";
  bool _isPositive = true;
  bool _yuklendi = false;
  Map<String, dynamic> _orjinalHisseData = {};

  @override
  void initState() {
    super.initState();
    _canliVeriCek();
  }

  Future<void> _canliVeriCek() async {
    try {
      final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/${widget.kod}.IS?range=1d&interval=1d");
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final res = json.decode(response.body);
        final meta = res['chart']['result'][0]['meta'];

        double p = meta['regularMarketPrice']?.toDouble() ?? 0.0;
        double onceki = meta['previousClose']?.toDouble() ?? meta['chartPreviousClose']?.toDouble() ?? p;
        double c = onceki > 0 ? ((p - onceki) / onceki) * 100 : 0.0;

        if (mounted) {
          setState(() {
            _fiyat = "₺${p.toStringAsFixed(2)}";
            _oran = "${c >= 0 ? '+' : ''}${c.toStringAsFixed(2)}%";
            _isPositive = c >= 0;
            _yuklendi = true;
            _orjinalHisseData = {
              "kod": widget.kod,
              "sembol": "${widget.kod}.IS",
              "fiyat": p.toString(),
              "oran": _oran,
              "isPositive": _isPositive,
              "adet": "0",
              "maliyet": 0,
              "isPiyasa": true
            };
          });
        }
      } else {
        if (mounted) setState(() => _yuklendi = true);
      }
    } catch (e) {
      if (mounted) setState(() => _yuklendi = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: hisseLogosu(widget.kod, _isPositive),
      title: Text(widget.kod, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(getTamAd(widget.kod), style: const TextStyle(fontSize: 12, color: Colors.grey)),
      trailing: _yuklendi
          ? Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(_fiyat, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: _isPositive ? Colors.green : Colors.red, borderRadius: BorderRadius.circular(4)),
            child: Text(_oran, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
          ),
        ],
      )
          : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      onTap: () {
        if (_yuklendi && _orjinalHisseData.isNotEmpty) {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => HisseDetaySayfasi(hisse: _orjinalHisseData)));
        }
      },
    );
  }
}
// ============================================================================
// 🔥 DETAY SAYFASI, İNTERAKTİF GRAFİK VE İNDİKATÖRLER 🔥
// ============================================================================

class HisseDetaySayfasi extends StatefulWidget {
  final Map<String, dynamic> hisse;
  const HisseDetaySayfasi({super.key, required this.hisse});
  @override State<HisseDetaySayfasi> createState() => _HisseDetaySayfasiState();
}
List<Map<String, dynamic>> _temettuGecmisi = [];
bool _temettuYukleniyor = true;
class _HisseDetaySayfasiState extends State<HisseDetaySayfasi> {
  List<double> _grafikVerileri = [];
  List<int> _grafikZamanlari = [];
  bool _yukleniyor = true;
  String _seciliPeriyot = '1G';
  int? _seciliIndex;
  String? _varsayilanFiyat;
  String? _varsayilanOran;
  bool? _varsayilanIsPositive;
  String _high = "..."; String _low = "..."; String _tavan = "..."; String _taban = "...";
  String _rsiDegeri = "..."; String _macdDegeri = "..."; String _stochDegeri = "...";
  Future<void> _temettuVerileriniCek() async {
    // 🔥 1. ADIM: SAYFA AÇILIR AÇILMAZ ESKİ VERİYİ ZORLA SİLİYORUZ (Aselsan'ın verisi ICUGS'de kalmasın)
    if (mounted) {
      setState(() {
        _temettuYukleniyor = true;
        _temettuGecmisi = []; // Listeyi tamamen sıfırla!
      });
    }

    String anaKod = widget.hisse["kod"].toString().toUpperCase();

    // Altın/Gümüş/Kripto Filtresi
    bool isHisse = !anaKod.contains("ALTIN") && !anaKod.contains("GÜMÜŞ") && !anaKod.contains("GUMUS") && !anaKod.contains("BTC") && !anaKod.contains("USD");

    if (!isHisse) {
      if (mounted) setState(() { _temettuYukleniyor = false; });
      return;
    }

    try {
      final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/$anaKod.IS?range=5y&interval=1mo&events=div");
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final res = json.decode(response.body);
        final result = res['chart']['result'][0];
        List<Map<String, dynamic>> geciciListe = [];

        if (result.containsKey('events') && result['events'].containsKey('dividends')) {
          Map<String, dynamic> divMap = result['events']['dividends'];

          divMap.forEach((key, value) {
            double miktar = value['amount']?.toDouble() ?? 0.0;
            int timestamp = value['date'] ?? 0;
            DateTime tarih = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);

            geciciListe.add({
              "tarih": "${tarih.day}.${tarih.month}.${tarih.year}",
              "yil": tarih.year,
              "miktar": miktar,
              "safTarih": tarih
            });
          });

          geciciListe.sort((a, b) => b['safTarih'].compareTo(a['safTarih']));
        }

        if (mounted) {
          setState(() {
            _temettuGecmisi = geciciListe;
            _temettuYukleniyor = false;
          });
        }
      } else {
        // 🔥 2. ADIM: EĞER YAHOO'DAN CEVAP GELMEZSE (Temettü yoksa) YÜKLEMEYİ BİTİR
        if (mounted) setState(() => _temettuYukleniyor = false);
      }
    } catch (e) {
      // Hata olursa yine yüklemeyi bitir (Sonsuz dönmesin)
      if (mounted) setState(() => _temettuYukleniyor = false);
    }
  }

  @override void initState() { super.initState(); _grafikGecmisiniCek(); _temettuVerileriniCek(); }


  double _hesaplaRSI(List<double> prices, int period) {
    if (prices.length <= period) return 50.0;
    double gains = 0.0, losses = 0.0;
    for (int i = 1; i <= period; i++) {
      double diff = prices[i] - prices[i - 1];
      if (diff > 0) gains += diff; else losses -= diff;
    }
    double avgGain = gains / period; double avgLoss = losses / period;
    if (avgLoss == 0) return 100.0;
    for (int i = period + 1; i < prices.length; i++) {
      double diff = prices[i] - prices[i - 1];
      double gain = diff > 0 ? diff : 0.0; double loss = diff < 0 ? -diff : 0.0;
      avgGain = (avgGain * (period - 1) + gain) / period; avgLoss = (avgLoss * (period - 1) + loss) / period;
    }
    return 100 - (100 / (1 + (avgGain / avgLoss)));
  }

  double _hesaplaEMA(List<double> prices, int period) {
    if (prices.isEmpty) return 0;
    double k = 2 / (period + 1); double ema = prices.first;
    for (int i = 1; i < prices.length; i++) ema = (prices[i] - ema) * k + ema;
    return ema;
  }

  double _hesaplaStoch(List<double> highs, List<double> lows, List<double> closes, int period) {
    if (closes.length < period) return 50.0;
    double currentClose = closes.last;
    double highestHigh = highs.sublist(highs.length - period).reduce((a, b) => a > b ? a : b);
    double lowestLow = lows.sublist(lows.length - period).reduce((a, b) => a < b ? a : b);
    if (highestHigh == lowestLow) return 50.0;
    return ((currentClose - lowestLow) / (highestHigh - lowestLow)) * 100;
  }

  Future<void> _grafikGecmisiniCek() async {
    if (!mounted) return; setState(() => _yukleniyor = true);
    try {
      String kod = widget.hisse['sembol'] ?? widget.hisse['kod'].toString().toUpperCase() + ".IS";
      String range = '1d'; String interval = '15m'; int limit = 9999;
      if (_seciliPeriyot == '1H') { range = '5d'; interval = '1h'; }
      else if (_seciliPeriyot == '1A') { range = '3mo'; interval = '1d'; limit = 22; }
      else if (_seciliPeriyot == '1Y') { range = '2y'; interval = '1d'; limit = 252; }

      final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/$kod?range=$range&interval=$interval");
      final response = await http.get(url).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final res = json.decode(response.body); final chartData = res['chart']['result'][0];
        final indicators = chartData['indicators']['quote'][0];
        final meta = chartData['meta'];
        double currentPrice = meta['regularMarketPrice']?.toDouble() ?? 0.0;
        double prevClose = meta['previousClose']?.toDouble() ?? meta['chartPreviousClose']?.toDouble() ?? currentPrice;

        double carpan = 1.0; String anaKod = widget.hisse['kod'].toString().toUpperCase();
        if ((anaKod == "GR ALTIN" || anaKod == "GR GÜMÜŞ") && currentPrice > 0) {
          double tlFiyat = double.tryParse(widget.hisse['fiyat'].toString().replaceAll(',', '')) ?? 0.0;
          carpan = tlFiyat / currentPrice;
        }

        List<double> hamVeri = []; List<int> hamZaman = [];
        List<double> hamHigh = []; List<double> hamLow = [];
        List<dynamic> closes = indicators['close'] ?? [];
        List<dynamic> timestamps = chartData['timestamp'] ?? [];
        List<dynamic> hD = indicators['high'] ?? [];
        List<dynamic> lD = indicators['low'] ?? [];

        for (int i = 0; i < closes.length; i++) {
          if (closes[i] != null && timestamps.length > i) {
            double c = closes[i].toDouble() * carpan;
            hamVeri.add(c); hamZaman.add(timestamps[i] as int);
            hamHigh.add((hD.length > i && hD[i] != null) ? hD[i].toDouble() * carpan : c);
            hamLow.add((lD.length > i && lD[i] != null) ? lD[i].toDouble() * carpan : c);
          }
        }

        String rsiS = "..."; String macdS = "..."; String stochS = "...";
        if (hamVeri.length > 30) {
          rsiS = _hesaplaRSI(hamVeri, 14).toStringAsFixed(2);
          macdS = (_hesaplaEMA(hamVeri, 12) - _hesaplaEMA(hamVeri, 26)).toStringAsFixed(2);
          stochS = _hesaplaStoch(hamHigh, hamLow, hamVeri, 14).toStringAsFixed(2);
        }

        List<double> finalV = hamVeri; List<int> finalZ = hamZaman;
        if (limit < hamVeri.length) { finalV = hamVeri.sublist(hamVeri.length - limit); finalZ = hamZaman.sublist(hamZaman.length - limit); }

        if (mounted) setState(() {
          _grafikVerileri = finalV; _grafikZamanlari = finalZ; _rsiDegeri = rsiS; _macdDegeri = macdS; _stochDegeri = stochS;
          _yukleniyor = false;

          // 🔥 YENİ SİSTEM: Seçili periyodun (Grafiğin) En Yüksek ve En Düşüğünü buluyoruz!
          double periodHigh = finalV.isNotEmpty ? finalV.reduce((a, b) => a > b ? a : b) : 0.0;
          double periodLow = finalV.isNotEmpty ? finalV.reduce((a, b) => a < b ? a : b) : 0.0;

          _high = periodHigh.toStringAsFixed(2);
          _low = periodLow.toStringAsFixed(2);

          bool isBist = !anaKod.contains("BTC") && !anaKod.contains("ALTIN");
          if (isBist) { _tavan = (prevClose * carpan * 1.10).toStringAsFixed(2); _taban = (prevClose * carpan * 0.90).toStringAsFixed(2); } else { _tavan = "Limit Yok"; _taban = "Limit Yok"; }
        });
      }
    } catch (e) { if (mounted) setState(() => _yukleniyor = false); }
  }

  void _dokunmaGuncelle(double dx, double width) {
    if (_grafikVerileri.isEmpty) return;
    int index = (dx / (width / (_grafikVerileri.length - 1))).round().clamp(0, _grafikVerileri.length - 1);
    setState(() => _seciliIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    bool isPositive = _varsayilanIsPositive ?? widget.hisse['isPositive'] ?? true;
    Color temaRengi = isPositive ? Colors.green : Colors.red;
    String kod = widget.hisse["kod"]; String birim = getParaBirimi(kod);

    // İlk açılışta eski fiyatı gösterir, grafik yüklenince dokunmasan bile grafiğin en son güncel fiyatına (180 TL'ye) eşitler.
    String fiyat = widget.hisse["fiyat"].toString().replaceAll('₺', '').replaceAll('\$', '');
    if (!_yukleniyor && _grafikVerileri.isNotEmpty) {
      fiyat = (_seciliIndex != null ? _grafikVerileri[_seciliIndex!] : _grafikVerileri.last).toStringAsFixed(2);
    }

    // 🔥 KÂR / ZARAR MATEMATİĞİ 🔥
    double adet = double.tryParse(widget.hisse["adet"].toString().replaceAll(" Adet", "")) ?? 0.0;
    double maliyet = double.tryParse(widget.hisse["maliyet"].toString()) ?? 0.0;
    double guncelFiyat = double.tryParse(fiyat) ?? 0.0;
    double karZararTL = (guncelFiyat - maliyet) * adet;
    double karZararYuzde = maliyet > 0 ? ((guncelFiyat - maliyet) / maliyet) * 100 : 0.0;
    bool isKzPositive = karZararTL >= 0;

    return Scaffold(
      appBar: AppBar(title: Text("$kod Detayı"), actions: [alarmZili(context, kod, double.tryParse(fiyat) ?? 0)]),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [hisseLogosu(kod, isPositive), const SizedBox(width: 15), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(kod, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)), Text(getTamAd(kod), style: const TextStyle(color: Colors.grey))])]),
            const SizedBox(height: 15),

            // 🔥 İŞTE KAYIP TARİH/SAAT KODU (PARMAĞINI KAYDIRINCA ÇIKACAK) 🔥
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("$birim$fiyat", style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
                if (_seciliIndex != null && _grafikZamanlari.isNotEmpty && _grafikZamanlari.length > _seciliIndex!)
                  Text(
                    DateTime.fromMillisecondsSinceEpoch(_grafikZamanlari[_seciliIndex!] * 1000).toString().substring(0, 16),
                    style: const TextStyle(color: Colors.orange, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
              ],
            ),
            const SizedBox(height: 20),

            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: ['1G', '1H', '1A', '1Y'].map((p) => GestureDetector(onTap: () { setState(() => _seciliPeriyot = p); _grafikGecmisiniCek(); }, child: Container(padding: const EdgeInsets.all(10), color: _seciliPeriyot == p ? Colors.indigo : Colors.grey[300], child: Text(p)))).toList()),
            const SizedBox(height: 20),

            SizedBox(height: 250, width: double.infinity, child: _yukleniyor ? const Center(child: CircularProgressIndicator()) : LayoutBuilder(builder: (context, c) => GestureDetector(onHorizontalDragUpdate: (d) => _dokunmaGuncelle(d.localPosition.dx, c.maxWidth), onHorizontalDragEnd: (d) => setState(() => _seciliIndex = null), child: CustomPaint(painter: GrafikCizici(_grafikVerileri, temaRengi, _seciliIndex))))),
            const SizedBox(height: 30),

            // 🔥 EĞER HİSSE PORTFÖYÜNDEYSE KÂR/ZARAR ÇIKAR, ARAMADAN GELDİYSEN GİZLENİR 🔥
            if (adet > 0) ...[
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: isKzPositive ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: isKzPositive ? Colors.green : Colors.red, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("💼 Portföy Durumum", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        Text("Toplam: $birim${(guncelFiyat * adet).toStringAsFixed(2)}", style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text("Sahip Olunan: $adet Adet", style: const TextStyle(fontSize: 13)),
                          Text("Maliyet: $birim${maliyet.toStringAsFixed(2)}", style: const TextStyle(fontSize: 13)),
                        ]),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          const Text("Kâr / Zarar", style: TextStyle(fontSize: 11, color: Colors.grey)),
                          Text(
                            "${isKzPositive ? '+' : ''}$birim${karZararTL.toStringAsFixed(2)} (%${karZararYuzde.toStringAsFixed(2)})",
                            style: TextStyle(color: isKzPositive ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ]),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
            ],
            const Text("Teknik Analiz", style: TextStyle(fontWeight: FontWeight.bold)),
            _bilgiSatiri("RSI (14)", _rsiDegeri), _bilgiSatiri("MACD", _macdDegeri), _bilgiSatiri("Stochastic", _stochDegeri),
            const Divider(),
            _bilgiSatiri("$_seciliPeriyot En Yüksek", _high),
            _bilgiSatiri("$_seciliPeriyot En Düşük", _low),

            // 🔥 TAVAN VE TABAN SADECE 1G SEÇİLİYSE GÖRÜNÜR 🔥
            if (_seciliPeriyot == '1G') ...[
              _bilgiSatiri("Tavan Limit", _tavan),
              _bilgiSatiri("Taban Limit", _taban),
            ], // 🚨 İŞTE SENİN KODDA EKSİK OLAN VE ORTALIĞI KARIŞTIRAN YER BURASIYDI! 🚨

            // 🔥 SADECE GERÇEK HİSSELERDE TEMETTÜ KARTINI GÖSTER (ALTIN/GÜMÜŞTE GİZLE) 🔥
            if (!kod.toUpperCase().contains("ALTIN") && !kod.toUpperCase().contains("GÜMÜŞ") && !kod.toUpperCase().contains("GUMUS") && !kod.toUpperCase().contains("BTC") && !kod.toUpperCase().contains("USD")) ...[
              const SizedBox(height: 30),
              const Text("💰 Temettü (Kâr Payı) Geçmişi", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const Divider(),

              if (_temettuYukleniyor)
                const Center(child: CircularProgressIndicator())
              else if (_temettuGecmisi.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text("Bu hisseye ait son 5 yılda temettü ödemesi bulunamadı.", style: TextStyle(color: Colors.grey)),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _temettuGecmisi.length > 5 ? 5 : _temettuGecmisi.length,
                  itemBuilder: (context, index) {
                    var temettu = _temettuGecmisi[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      child: ListTile(
                        leading: const Icon(Icons.monetization_on, color: Colors.amber),
                        title: Text("${temettu['yil']} Yılı Ödemesi", style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text("Ödeme Tarihi: ${temettu['tarih']}"),
                        trailing: Text(
                          "₺${temettu['miktar'].toStringAsFixed(2)}",
                          style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                    );
                  },
                ),
            ], // 🔥 TEMETTÜ IF BLOĞUNUN KAPANIŞI
          ],
        ),
      ),
    );
  }
  Widget _bilgiSatiri(String b, String d) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(b), Text(d, style: const TextStyle(fontWeight: FontWeight.bold))]));
}

class GrafikCizici extends CustomPainter {
  final List<double> veriler; final Color renk; final int? seciliIndex;
  GrafikCizici(this.veriler, this.renk, this.seciliIndex);
  @override
  void paint(Canvas canvas, Size size) {
    if (veriler.isEmpty) return;
    double minV = veriler.reduce((a, b) => a < b ? a : b); double maxV = veriler.reduce((a, b) => a > b ? a : b);
    double dx = size.width / (veriler.length - 1); double dy = size.height / (maxV - minV);
    Path p = Path()..moveTo(0, size.height - (veriler[0] - minV) * dy);
    for (int i = 1; i < veriler.length; i++) p.lineTo(i * dx, size.height - (veriler[i] - minV) * dy);
    canvas.drawPath(p, Paint()..color = renk..strokeWidth = 3..style = PaintingStyle.stroke);
    if (seciliIndex != null) canvas.drawCircle(Offset(seciliIndex! * dx, size.height - (veriler[seciliIndex!] - minV) * dy), 6, Paint()..color = Colors.indigo);
  }
  @override bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class YeniHisseEkleFormu extends StatefulWidget {
  const YeniHisseEkleFormu({super.key});
  @override State<YeniHisseEkleFormu> createState() => _YeniHisseEkleFormuState();
}

class _YeniHisseEkleFormuState extends State<YeniHisseEkleFormu> {
  final kodC = TextEditingController();
  final adetC = TextEditingController();
  final fiyatC = TextEditingController();
  final _formKey = GlobalKey<FormState>(); // 🔥 1. Doğrulama Motoru (Boş geçirmemek için)

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      // 🔥 2. TextField'ları Form içine alıyoruz
      child: Form(
        key: _formKey,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 🔥 3. AUTOCOMPLETE (Otomatik Tamamlama) Şovu
              Autocomplete<String>(
                optionsBuilder: (TextEditingValue textEditingValue) {
                  if (textEditingValue.text.isEmpty) return const Iterable<String>.empty();
                  // Klavyeden girilen harfi içerenleri borsa listemizden süzüp getiriyor
                  return borsaHisseleriListesi.where((String option) {
                    return option.contains(textEditingValue.text.toUpperCase());
                  });
                },
                onSelected: (String selection) {
                  kodC.text = selection; // Listeden seçileni değişkene aktar
                },
                fieldViewBuilder: (context, controller, focusNode, onEditingComplete) {
                  return TextFormField(
                    controller: controller,
                    focusNode: focusNode,
                    decoration: const InputDecoration(labelText: "Hisse Kodu (Örn: THYAO)", prefixIcon: Icon(Icons.search)),
                    validator: (value) => value == null || value.isEmpty ? "Hisse kodu boş olamaz!" : null,
                    onChanged: (val) => kodC.text = val, // Klavyeden yazıldıkça eşitle
                  );
                },
              ),
              const SizedBox(height: 10),

              // 🔥 4. TextFormField ile Boş Bırakılamaz Yapıyoruz
              TextFormField(
                controller: adetC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: "Adet", prefixIcon: Icon(Icons.numbers)),
                validator: (value) => value == null || value.isEmpty ? "Adet girmelisin kanka!" : null,
              ),
              const SizedBox(height: 10),

              TextFormField(
                controller: fiyatC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: "Maliyet Fiyatı", prefixIcon: Icon(Icons.currency_lira)),
                validator: (value) => value == null || value.isEmpty ? "Maliyet bedava olamaz!" : null,
              ),
              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                height: 45,
                child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
                    onPressed: () async { // 🔥 DİKKAT: Buraya 'async' geldi
                      if (_formKey.currentState!.validate()) {
                        String girilenKod = kodC.text.toUpperCase();
                        double girilenAdet = double.tryParse(adetC.text) ?? 0.0;
                        double girilenMaliyet = double.tryParse(fiyatC.text.replaceAll(',', '.')) ?? 0.0;
                        String userId = FirebaseAuth.instance.currentUser!.uid;

                        // 🔥 1. ADIM: Bu hisse zaten portföyümüzde var mı diye bakıyoruz
                        var mevcutHisseSorgusu = await FirebaseFirestore.instance
                            .collection('portfoyum')
                            .where('userId', isEqualTo: userId)
                            .where('kod', isEqualTo: girilenKod)
                            .get();

                        if (mevcutHisseSorgusu.docs.isNotEmpty) {
                          // 🔥 2. ADIM: HİSSE ZATEN VARSA ÜSTÜNE EKLE VE MALİYET ORTALAMASI YAP
                          var doc = mevcutHisseSorgusu.docs.first;

                          double eskiAdet = double.tryParse(doc['adet'].toString().replaceAll(" Adet", "")) ?? 0.0;
                          double eskiMaliyet = double.tryParse(doc['maliyet'].toString()) ?? 0.0;

                          // Matematik Şovu: Ağırlıklı Ortalama Maliyet Hesaplama
                          double toplamAdet = eskiAdet + girilenAdet;
                          double yeniOrtalamaMaliyet = ((eskiAdet * eskiMaliyet) + (girilenAdet * girilenMaliyet)) / toplamAdet;

                          await doc.reference.update({
                            "adet": "${toplamAdet.toInt()} Adet",
                            "maliyet": yeniOrtalamaMaliyet,
                            "fiyat": fiyatC.text.replaceAll(',', '.'),
                          });

                        } else {
                          // 🔥 3. ADIM: HİSSE PORTFÖYDE HİÇ YOKSA SIFIRDAN EKLE (Senin eski kodun aynısı)
                          await FirebaseFirestore.instance.collection('portfoyum').add({
                            "userId": userId,
                            "kod": girilenKod,
                            "adet": "${girilenAdet.toInt()} Adet",
                            "maliyet": girilenMaliyet,
                            "fiyat": fiyatC.text.replaceAll(',', '.'),
                            "alarmlar": []
                          });
                        }

                        if (mounted) Navigator.pop(context); // Kaydedince menüyü kapat
                      }
                    },
                    child: const Text("Kaydet", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
                ),
              )
            ]
        ),
      ),
    );
  }
}
// ============================================================================
// 🔥 GÜNÜN YILDIZLARI (YÜKSELENLER / DÜŞENLER / HACİMLİLER) 🔥
// ============================================================================

class GununYildizlariSayfasi extends StatefulWidget {
  const GununYildizlariSayfasi({super.key});
  @override State<GununYildizlariSayfasi> createState() => _GununYildizlariSayfasiState();
}

class _GununYildizlariSayfasiState extends State<GununYildizlariSayfasi> {
  bool _yukleniyor = true;
  List<Map<String, dynamic>> _hisseler = [];

  // Piyasayı yormamak ve API banı yememek için BIST 100 hisseleri üzerinden analiz yapıyoruz (Altın Oran)
  final List<String> _bist100 = [
    'AGHOL', 'AKBNK', 'AKCNS', 'AKFGY', 'AKFYE', 'AKSA', 'AKSEN', 'ALARK', 'ALBRK', 'ALFAS',
    'ARCLK', 'ASELS', 'ASTOR', 'ASUZU', 'AYDEM', 'BAGFS', 'BERA', 'BIENY', 'BIMAS', 'BIOEN',
    'BOBET', 'BRSAN', 'BRYAT', 'BUCIM', 'CANTE', 'CCOLA', 'CIMSA', 'CWENE', 'DOAS', 'DOHOL',
    'ECILC', 'ECZYT', 'EGEEN', 'EKGYO', 'ENERY', 'ENJSA', 'ENKAI', 'EREGL', 'EUPWR', 'EUREN',
    'FROTO', 'GARAN', 'GENIL', 'GESAN', 'GLYHO', 'GUBRF', 'GWIND', 'HALKB', 'HEKTS', 'IMASM',
    'INVEO', 'ISCTR', 'ISDMR', 'ISGYO', 'ISMEN', 'IZENR', 'KCAER', 'KCHOL', 'KLSER', 'KMPUR',
    'KONTR', 'KONYA', 'KOZAA', 'KOZAL', 'KRDMD', 'KZBGY', 'MAVI', 'MGROS', 'MIATK', 'ODAS',
    'OTKAR', 'OYAKC', 'PENTI', 'PETKM', 'PGSUS', 'PSGYO', 'QUAGR', 'SAHOL', 'SASA', 'SAYAS',
    'SISE', 'SKBNK', 'SMRTG', 'SOKM', 'TABGD', 'TAVHL', 'TCELL', 'THYAO', 'TKFEN', 'TOASO',
    'TSKB', 'TTKOM', 'TTRAK', 'TUKAS', 'TUPRS', 'ULKER', 'VAKBN', 'VESBE', 'VESTL', 'YKBNK'
  ];

  @override void initState() { super.initState(); _verileriCek(); }

  Future<void> _verileriCek() async {
    List<Map<String, dynamic>> geciciListe = [];

    await Future.wait(_bist100.map((kod) async {
      try {
        final url = Uri.parse("https://query2.finance.yahoo.com/v8/finance/chart/$kod.IS?range=1d&interval=1d");
        final response = await http.get(url);
        if (response.statusCode == 200) {
          final res = json.decode(response.body);
          final meta = res['chart']['result'][0]['meta'];

          double p = meta['regularMarketPrice']?.toDouble() ?? 0.0;
          double onceki = meta['previousClose']?.toDouble() ?? meta['chartPreviousClose']?.toDouble() ?? p;
          int hacim = meta['regularMarketVolume'] ?? 0;

          double c = 0.0; if (onceki > 0) c = ((p - onceki) / onceki) * 100;

          if (p > 0) {
            geciciListe.add({
              "kod": kod,
              "fiyat": p,
              "degisimYuzde": c,
              "hacim": hacim,
              "isPositive": c >= 0
            });
          }
        }
      } catch (e) {}
    }));

    if (mounted) setState(() { _hisseler = geciciListe; _yukleniyor = false; });
  }

  String _hacimFormatla(int hacim) {
    if (hacim > 1000000) return "${(hacim / 1000000).toStringAsFixed(1)}M Lot";
    if (hacim > 1000) return "${(hacim / 1000).toStringAsFixed(1)}B Lot";
    return "$hacim Lot";
  }

  Widget _listeOlustur(List<Map<String, dynamic>> liste, String siralamaTuru) {
    if (_yukleniyor) return const Center(child: CircularProgressIndicator());
    if (liste.isEmpty) return const Center(child: Text("Veri çekilemedi."));

    // Sıralama Algoritmaları
    if (siralamaTuru == 'yukselen') {
      liste.sort((a, b) => b['degisimYuzde'].compareTo(a['degisimYuzde'])); // Büyükten küçüğe
    } else if (siralamaTuru == 'dusen') {
      liste.sort((a, b) => a['degisimYuzde'].compareTo(b['degisimYuzde'])); // Küçükten büyüğe
    } else if (siralamaTuru == 'hacim') {
      liste.sort((a, b) => b['hacim'].compareTo(a['hacim'])); // Hacme göre büyükten küçüğe
    }

    return ListView.builder(
      itemCount: liste.length,
      itemBuilder: (context, i) {
        var hisse = liste[i];
        return ListTile(
          leading: hisseLogosu(hisse['kod'], hisse['isPositive']),
          title: Text(hisse['kod'], style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(siralamaTuru == 'hacim' ? "Hacim: ${_hacimFormatla(hisse['hacim'])}" : getTamAd(hisse['kod'])),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text("₺${hisse['fiyat'].toStringAsFixed(2)}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: hisse['isPositive'] ? Colors.green : Colors.red, borderRadius: BorderRadius.circular(4)),
                  child: Text("${hisse['isPositive'] ? '+' : ''}${hisse['degisimYuzde'].toStringAsFixed(2)}%", style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))
              ),
            ],
          ),
          onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: (context) => HisseDetaySayfasi(
                hisse: {"kod": hisse['kod'], "sembol": "${hisse['kod']}.IS", "fiyat": hisse['fiyat'].toString(), "oran": "${hisse['degisimYuzde'].toStringAsFixed(2)}%", "isPositive": hisse['isPositive'], "adet": "0", "maliyet": 0, "isPiyasa": true}
            )));
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text("Piyasa Özeti (BIST 100)"),
          bottom: const TabBar(
            indicatorColor: Colors.amberAccent,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white54,
            tabs: [
              Tab(icon: Icon(Icons.trending_up, color: Colors.green), text: "Yükselenler"),
              Tab(icon: Icon(Icons.trending_down, color: Colors.red), text: "Düşenler"),
              Tab(icon: Icon(Icons.bar_chart, color: Colors.blue), text: "Hacimliler"),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _listeOlustur(List.from(_hisseler), 'yukselen'),
            _listeOlustur(List.from(_hisseler), 'dusen'),
            _listeOlustur(List.from(_hisseler), 'hacim'),
          ],
        ),
      ),
    );
  }
}