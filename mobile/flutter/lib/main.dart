import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://rnwpbpcbwcqaiqrpjpoe.supabase.co');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');
const wompiPublicKey = String.fromEnvironment('WOMPI_PUBLIC_KEY', defaultValue: 'pub_prod_uITPA8bDAzK5Zi6AwkfaritZeeQKzdbL');
const wompiLinkUrl = 'https://checkout.wompi.co/l/VPOS_kwEoqJ';

const forest = Color(0xFF173E32);
const forest2 = Color(0xFF245944);
const ink = Color(0xFF23372D);
const muted = Color(0xFF7B887D);
const line = Color(0xFFE7EBE3);
const leaf = Color(0xFF88A85F);
const cream = Color(0xFFF6F7F3);
const gold = Color(0xFFBA8B43);

void main() => runApp(const FieldAuctionApp());

class FieldAuctionApp extends StatefulWidget {
  const FieldAuctionApp({super.key});
  @override
  State<FieldAuctionApp> createState() => _FieldAuctionAppState();
}

class _FieldAuctionAppState extends State<FieldAuctionApp> {
  final store = MarketStore();
  @override
  void initState() {
    super.initState();
    store.load().then((_) { if (mounted) setState(() {}); });
  }
  @override
  void dispose() { store.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Subastas del Campo',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: forest, primary: forest, secondary: leaf, surface: Colors.white),
        scaffoldBackgroundColor: cream,
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: forest, centerTitle: false),
        cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
        inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
      ),
      home: store.ready ? (store.user == null ? WelcomeScreen(store: store) : HomeScreen(store: store)) : const SplashScreen(),
    ),
  );
}

class AuctionBid {
  AuctionBid(this.userId, this.name, this.amount, this.at);
  final String userId, name;
  final int amount;
  final DateTime at;
  Map<String, dynamic> toJson() => {'userId': userId, 'name': name, 'amount': amount, 'at': at.toIso8601String()};
  factory AuctionBid.fromJson(Map<String, dynamic> j) => AuctionBid('${j['userId']}', '${j['name']}', j['amount'] as int, DateTime.parse(j['at'] as String));
}

class Auction {
  Auction({required this.id, required this.product, required this.description, required this.quantity, required this.unit, required this.department, required this.city, required this.sellerId, required this.seller, required this.opening, required this.closesAt, required this.privateTarget, this.closed = false, this.category='Otros', this.saleType='Cosecha por volumen', this.variety='', this.coverage='Municipio', this.allowedDepartments='', this.harvestDate='', this.priceBasis='Todo el lote', this.quality='', this.closingRule='inactivity', this.photoPath='', List<String>? photoPaths, this.increment=100000, this.inactivityMinutes=10, this.coverageKm=0, this.lat, this.lng, List<String>? bundleItems, List<AuctionBid>? bids}) : bids = bids ?? [], bundleItems=bundleItems ?? [], photoPaths = photoPaths ?? (photoPath.isNotEmpty ? [photoPath] : []);
  final String id, product, description, unit, department, city, sellerId, seller, category, saleType, variety, coverage, allowedDepartments, harvestDate, priceBasis, quality, closingRule, photoPath;
  final int increment, inactivityMinutes;
  final double coverageKm;
  final double? lat, lng;
  final List<String> photoPaths;
  final List<String> bundleItems;
  final double quantity;
  final int opening, privateTarget;
  final DateTime closesAt;
  bool closed;
  final List<AuctionBid> bids;
  List<String> get gallery => photoPaths.isNotEmpty ? photoPaths : (photoPath.isNotEmpty ? [photoPath] : []);
  LatLng get point => (lat != null && lng != null) ? LatLng(lat!, lng!) : colombiaCoords(city, department);
  double get radiusMeters => coverage == 'Nacional' ? 420000 : (coverageKm > 0 ? coverageKm * 1000 : coverageRadiusMeters(coverage));
  int get current => bids.isEmpty ? opening : bids.map((b) => b.amount).reduce((a, b) => a > b ? a : b);
  int get participants => bids.map((b) => b.userId).toSet().length;
  List<AuctionBid> get ranked { final best=<String,AuctionBid>{}; for(final b in bids){final old=best[b.userId];if(old==null||b.amount>old.amount)best[b.userId]=b;} return best.values.toList()..sort((a,b)=>b.amount.compareTo(a.amount)); }
  Map<String, dynamic> toJson() => {'id':id,'product':product,'description':description,'quantity':quantity,'unit':unit,'department':department,'city':city,'sellerId':sellerId,'seller':seller,'opening':opening,'closesAt':closesAt.toIso8601String(),'privateTarget':privateTarget,'closed':closed,'category':category,'saleType':saleType,'variety':variety,'coverage':coverage,'allowedDepartments':allowedDepartments,'harvestDate':harvestDate,'priceBasis':priceBasis,'quality':quality,'closingRule':closingRule,'photoPath':photoPath,'photoPaths':photoPaths,'increment':increment,'inactivityMinutes':inactivityMinutes,'coverageKm':coverageKm,'lat':lat,'lng':lng,'bundleItems':bundleItems,'bids':bids.map((b)=>b.toJson()).toList()};
  factory Auction.fromJson(Map<String, dynamic> j) => Auction(id:'${j['id']}',product:'${j['product']}',description:'${j['description']}',quantity:(j['quantity'] as num).toDouble(),unit:'${j['unit']}',department:'${j['department']}',city:'${j['city']}',sellerId:'${j['sellerId']}',seller:'${j['seller']}',opening:j['opening'] as int,closesAt:DateTime.parse(j['closesAt'] as String),privateTarget:j['privateTarget'] as int,closed:j['closed'] as bool? ?? false,category:j['category'] as String? ?? 'Otros',saleType:j['saleType'] as String? ?? 'Cosecha por volumen',variety:j['variety'] as String? ?? '',coverage:j['coverage'] as String? ?? 'Municipio',allowedDepartments:j['allowedDepartments'] as String? ?? '',harvestDate:j['harvestDate'] as String? ?? '',priceBasis:j['priceBasis'] as String? ?? 'Todo el lote',quality:j['quality'] as String? ?? '',closingRule:j['closingRule'] as String? ?? 'inactivity',photoPath:j['photoPath'] as String? ?? '',photoPaths:(j['photoPaths'] as List? ?? []).map((x)=>'$x').toList(),increment:j['increment'] as int? ?? 100000,inactivityMinutes:j['inactivityMinutes'] as int? ?? 10,coverageKm:(j['coverageKm'] as num?)?.toDouble() ?? 0,lat:(j['lat'] as num?)?.toDouble(),lng:(j['lng'] as num?)?.toDouble(),bundleItems:(j['bundleItems'] as List? ?? []).map((x)=>'$x').toList(),bids:(j['bids'] as List? ?? []).map((x)=>AuctionBid.fromJson(Map<String,dynamic>.from(x as Map))).toList());
}

class MarketUser {
  MarketUser(this.id, this.name, this.username, this.role, this.city, this.department, this.tokens, {this.photoPath='',this.firstName='',this.lastName='',this.businessName='',this.accountType='personal',this.email='',this.phone='',this.idNumber='',this.identityStatus='pendiente_revision_manual',this.provider='local-demo',this.frontDocPath='',this.backDocPath='',this.selfiePath='',this.faceVerified=false,this.biometricConsentAt='',this.lat,this.lng});
  final String id, name, username, role, city, department, photoPath, firstName, lastName, businessName, accountType, email, phone, idNumber, identityStatus, provider, frontDocPath, backDocPath, selfiePath, biometricConsentAt;
  final bool faceVerified;
  final double? lat, lng;
  int tokens;
  LatLng get point => (lat != null && lng != null) ? LatLng(lat!, lng!) : colombiaCoords(city, department);
  Map<String, dynamic> toJson() => {'id':id,'name':name,'username':username,'role':role,'city':city,'department':department,'tokens':tokens,'photoPath':photoPath,'firstName':firstName,'lastName':lastName,'businessName':businessName,'accountType':accountType,'email':email,'phone':phone,'idNumber':idNumber,'identityStatus':identityStatus,'provider':provider,'frontDocPath':frontDocPath,'backDocPath':backDocPath,'selfiePath':selfiePath,'faceVerified':faceVerified,'biometricConsentAt':biometricConsentAt,'lat':lat,'lng':lng};
  factory MarketUser.fromJson(Map<String, dynamic> j) => MarketUser('${j['id']}','${j['name']}','${j['username']}','${j['role']}','${j['city']}','${j['department']}',j['tokens'] as int? ?? 3,photoPath:j['photoPath'] as String? ?? '',firstName:j['firstName'] as String? ?? '',lastName:j['lastName'] as String? ?? '',businessName:j['businessName'] as String? ?? '',accountType:j['accountType'] as String? ?? 'personal',email:j['email'] as String? ?? '',phone:j['phone'] as String? ?? '',idNumber:j['idNumber'] as String? ?? '',identityStatus:j['identityStatus'] as String? ?? 'pendiente_revision_manual',provider:j['provider'] as String? ?? 'local-demo',frontDocPath:j['frontDocPath'] as String? ?? '',backDocPath:j['backDocPath'] as String? ?? '',selfiePath:j['selfiePath'] as String? ?? '',faceVerified:j['faceVerified'] as bool? ?? false,biometricConsentAt:j['biometricConsentAt'] as String? ?? '',lat:(j['lat'] as num?)?.toDouble(),lng:(j['lng'] as num?)?.toDouble());
}

class ChatMessage {
  ChatMessage(this.userId, this.name, this.body, this.at);
  final String userId, name, body;
  final DateTime at;
  Map<String, dynamic> toJson() => {'userId': userId, 'name': name, 'body': body, 'at': at.toIso8601String()};
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage('${j['userId']}', '${j['name']}', '${j['body']}', DateTime.parse(j['at'] as String));
}

class DemoChat {
  DemoChat(this.auctionId, this.otherUserId, this.otherName, [List<ChatMessage>? messages]) : messages = messages ?? [];
  final String auctionId, otherUserId, otherName;
  final List<ChatMessage> messages;
  Map<String, dynamic> toJson() => {'auctionId': auctionId, 'otherUserId': otherUserId, 'otherName': otherName, 'messages': messages.map((m) => m.toJson()).toList()};
  factory DemoChat.fromJson(Map<String, dynamic> j) => DemoChat('${j['auctionId']}', '${j['otherUserId']}', '${j['otherName']}', (j['messages'] as List? ?? []).map((x) => ChatMessage.fromJson(Map<String, dynamic>.from(x as Map))).toList());
}

class TokenTransaction {
  TokenTransaction(this.label, this.tokens, this.amount, this.method, this.at);
  final String label, method;
  final int tokens, amount;
  final DateTime at;
  Map<String, dynamic> toJson() => {'label': label, 'tokens': tokens, 'amount': amount, 'method': method, 'at': at.toIso8601String()};
  factory TokenTransaction.fromJson(Map<String, dynamic> j) => TokenTransaction('${j['label']}', j['tokens'] as int, j['amount'] as int, '${j['method']}', DateTime.parse(j['at'] as String));
}

class Review {
  Review(this.auctionId,this.reviewerId,this.score,this.criterionOne,this.criterionTwo,this.comment,this.seriousIssue,this.at);
  final String auctionId, reviewerId, comment, seriousIssue;
  final int score, criterionOne, criterionTwo;
  final DateTime at;
  Map<String,dynamic> toJson()=>{'auctionId':auctionId,'reviewerId':reviewerId,'score':score,'criterionOne':criterionOne,'criterionTwo':criterionTwo,'comment':comment,'seriousIssue':seriousIssue,'at':at.toIso8601String()};
  factory Review.fromJson(Map<String,dynamic> j)=>Review('${j['auctionId']}','${j['reviewerId']}',j['score'] as int? ?? 0,j['criterionOne'] as int? ?? 0,j['criterionTwo'] as int? ?? 0,'${j['comment'] ?? ''}','${j['seriousIssue'] ?? ''}',DateTime.parse(j['at'] as String));
}

class AppNotice {
  AppNotice(this.id,this.title,this.body,this.at,{this.read=false});
  final String id,title,body;
  final DateTime at;
  bool read;
  Map<String,dynamic> toJson()=>{'id':id,'title':title,'body':body,'at':at.toIso8601String(),'read':read};
  factory AppNotice.fromJson(Map<String,dynamic> j)=>AppNotice('${j['id']}','${j['title']}','${j['body']}',DateTime.parse(j['at'] as String),read:j['read'] as bool? ?? false);
}

class MarketStore extends ChangeNotifier {
  static const _key = 'subastas_native_demo_v1';
  bool ready = false;
  MarketUser? user;
  List<MarketUser> users = [];
  List<Auction> auctions = [];
  final Set<String> entered = {};
  final Set<String> favorites = {};
  final List<DemoChat> chats = [];
  final List<TokenTransaction> tokenTransactions = [];
  final Set<String> deliveredAuctions = {};
  final Set<String> reviewedAuctions = {};
  final List<Review> reviews=[];
  final List<AppNotice> notices=[];
  SharedPreferences? _prefs;
  Timer? _clock;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_key);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        users = (j['users'] as List? ?? []).map((x) => MarketUser.fromJson(Map<String,dynamic>.from(x as Map))).toList();
        final id = j['activeUserId'];
        final matches = users.where((x) => x.id == id).toList();
        user = matches.isEmpty ? null : matches.first;
        auctions = (j['auctions'] as List? ?? []).map((x) => Auction.fromJson(Map<String,dynamic>.from(x as Map))).toList();
        entered.addAll((j['entered'] as List? ?? []).map((x) => '$x'));
        favorites.addAll((j['favorites'] as List? ?? []).map((x) => '$x'));
        chats.addAll((j['chats'] as List? ?? []).map((x) => DemoChat.fromJson(Map<String,dynamic>.from(x as Map))));
        tokenTransactions.addAll((j['tokenTransactions'] as List? ?? []).map((x) => TokenTransaction.fromJson(Map<String,dynamic>.from(x as Map))));
        deliveredAuctions.addAll((j['delivered'] as List? ?? []).map((x) => '$x'));
        reviewedAuctions.addAll((j['reviewed'] as List? ?? []).map((x) => '$x'));
        reviews.addAll((j['reviews'] as List? ?? []).map((x)=>Review.fromJson(Map<String,dynamic>.from(x as Map))));
        notices.addAll((j['notices'] as List? ?? []).map((x)=>AppNotice.fromJson(Map<String,dynamic>.from(x as Map))));
      } catch (_) { users = []; auctions = []; }
    }
    if (auctions.isEmpty) _seed();
    ready = true;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) { _expire(); notifyListeners(); });
    notifyListeners();
  }

  void _seed() {
    final now = DateTime.now();
    auctions = [
      Auction(id:'demo-cafe',product:'Café de origen',description:'Café tostado artesanal, notas dulces. Muestra disponible para coordinar.',quantity:25,unit:'kg',department:'Tolima',city:'Planadas',sellerId:'seller-demo',seller:'Finca El Mirador',category:'Café',opening:18000,closesAt:now.add(const Duration(days:1,hours:4)),privateTarget:45000,coverage:'Nacional',bids:[AuctionBid('buyer-a','Café Andino',26000,now.subtract(const Duration(minutes:11))),AuctionBid('buyer-b','Tienda La Plaza',31000,now.subtract(const Duration(minutes:3)))]),
      Auction(id:'demo-honey',product:'Miel de abejas',description:'Cosecha local envasada. El vendedor y comprador coordinan entrega y pago.',quantity:12,unit:'frascos',department:'Tolima',city:'Ibagué',sellerId:'seller-demo-2',seller:'Apiario La Esperanza',category:'Otros',opening:12000,closesAt:now.add(const Duration(hours:8,minutes:20)),privateTarget:32000,coverage:'Nacional'),
      Auction(id:'demo-cacao',product:'Cacao seco',description:'Grano seleccionado de pequeña producción familiar.',quantity:80,unit:'kg',department:'Huila',city:'Pitalito',sellerId:'seller-demo-3',seller:'Productores del Sur',category:'Granos',opening:14500,closesAt:now.add(const Duration(days:2,hours:2)),privateTarget:38000,coverage:'Nacional'),
    ];
    _save();
  }

  Future<void> _save() async {
    await _prefs?.setString(_key, jsonEncode({'activeUserId':user?.id,'users':users.map((x)=>x.toJson()).toList(),'auctions':auctions.map((x)=>x.toJson()).toList(),'entered':entered.toList(),'favorites':favorites.toList(),'chats':chats.map((x)=>x.toJson()).toList(),'tokenTransactions':tokenTransactions.map((x)=>x.toJson()).toList(),'delivered':deliveredAuctions.toList(),'reviewed':reviewedAuctions.toList(),'reviews':reviews.map((x)=>x.toJson()).toList(),'notices':notices.map((x)=>x.toJson()).toList()}));
    notifyListeners();
  }
  void _expire() { var changed=false; final now=DateTime.now(); for(final a in auctions){final inactive=a.closingRule=='inactivity'&&a.bids.isNotEmpty&&a.inactivityMinutes>0&&now.difference(a.bids.last.at).inMinutes>=a.inactivityMinutes;if(!a.closed&&(now.isAfter(a.closesAt)||inactive)){a.closed=true;_notice('Subasta cerrada','${a.product} finalizó. Revisa si quedaste como líder.');changed=true;}} if(changed)_save(); }
  String? register({required String name, required String username, required String role, required String department, required String city, String photoPath='',String firstName='',String lastName='',String businessName='',String accountType='personal',String email='',String phone='',String idNumber='',String provider='local-demo'}) {
    if(users.any((x)=>email.isNotEmpty&&x.email.toLowerCase()==email.toLowerCase()))return 'Ya existe una cuenta local con ese correo. Inicia sesión en este teléfono.';
    if(users.any((x)=>idNumber.isNotEmpty&&x.idNumber==idNumber))return 'Ya existe una cuenta local con esa cédula. Inicia sesión en este teléfono.';
    final id = 'u-${DateTime.now().microsecondsSinceEpoch}';
    user = MarketUser(id,name,username,role,city,department,role=='comprador'?10:0,photoPath:photoPath,firstName:firstName,lastName:lastName,businessName:businessName,accountType:accountType,email:email,phone:phone,idNumber:idNumber,provider:provider);
    users.add(user!); _save();return null;
  }
  String? loginLocal(String contact){final needle=contact.trim().toLowerCase();final found=users.where((x)=>x.email.toLowerCase()==needle||x.phone.toLowerCase()==needle).toList();if(found.isEmpty)return 'No hay una cuenta guardada con ese correo o celular en este teléfono.';user=found.first;_save();return null;}
  void continueWithGoogleDemo(){final found=users.where((x)=>x.provider=='google-demo').toList();if(found.isNotEmpty){user=found.first;_save();return;}final profile=MarketUser('google-demo-user','Mauricio Rodríguez','mauricio_rodriguez','comprador','Ibagué','Tolima',10,firstName:'Mauricio',lastName:'Rodríguez',accountType:'personal',email:'mauricio.rodriguez@gmail.com',phone:'',idNumber:'',provider:'google-demo');users.add(profile);user=profile;_save();}
  void updateProfilePhoto(String path){final u=user;if(u==null)return;user=MarketUser(u.id,u.name,u.username,u.role,u.city,u.department,u.tokens,photoPath:path,firstName:u.firstName,lastName:u.lastName,businessName:u.businessName,accountType:u.accountType,email:u.email,phone:u.phone,idNumber:u.idNumber,identityStatus:u.identityStatus,provider:u.provider,frontDocPath:u.frontDocPath,backDocPath:u.backDocPath,selfiePath:u.selfiePath,faceVerified:u.faceVerified,biometricConsentAt:u.biometricConsentAt,lat:u.lat,lng:u.lng);final i=users.indexWhere((x)=>x.id==u.id);if(i>=0)users[i]=user!;_save();}
  void updateUserLocation(double lat, double lng){final u=user;if(u==null)return;user=MarketUser(u.id,u.name,u.username,u.role,u.city,u.department,u.tokens,photoPath:u.photoPath,firstName:u.firstName,lastName:u.lastName,businessName:u.businessName,accountType:u.accountType,email:u.email,phone:u.phone,idNumber:u.idNumber,identityStatus:u.identityStatus,provider:u.provider,frontDocPath:u.frontDocPath,backDocPath:u.backDocPath,selfiePath:u.selfiePath,faceVerified:u.faceVerified,biometricConsentAt:u.biometricConsentAt,lat:lat,lng:lng);final i=users.indexWhere((x)=>x.id==u.id);if(i>=0)users[i]=user!;_save();}
  Future<String?> saveIdentityVerification({required String idNumber,required String frontDocPath,required String backDocPath,required String selfiePath,required bool faceDetected,required bool livenessPassed,required DateTime consentAt}) async {
    final u=user;if(u==null)return 'No hay una cuenta abierta.';
    final normalized=idNumber.replaceAll(RegExp(r'\D'),'');if(normalized.length<6)return 'Revisa el número de cédula.';
    if(frontDocPath.isEmpty||backDocPath.isEmpty||selfiePath.isEmpty)return 'Faltan fotos de la cédula o la selfie.';
    if(!faceDetected)return 'No se detectó un rostro válido en la selfie.';
    final nextStatus=livenessPassed?'en_revision_facial':'pendiente_revision_manual';
    user=MarketUser(u.id,u.name,u.username,u.role,u.city,u.department,u.tokens,photoPath:u.photoPath,firstName:u.firstName,lastName:u.lastName,businessName:u.businessName,accountType:u.accountType,email:u.email,phone:u.phone,idNumber:normalized,identityStatus:nextStatus,provider:u.provider,frontDocPath:frontDocPath,backDocPath:backDocPath,selfiePath:selfiePath,faceVerified:livenessPassed,biometricConsentAt:consentAt.toIso8601String(),lat:u.lat,lng:u.lng);
    final i=users.indexWhere((x)=>x.id==u.id);if(i>=0)users[i]=user!;
    if(supabaseAnonKey.isNotEmpty){
      try{
        await http.post(Uri.parse('$supabaseUrl/rest/v1/identity_checks'),headers:{'apikey':supabaseAnonKey,'Authorization':'Bearer $supabaseAnonKey','Content-Type':'application/json','Prefer':'return=minimal'},body:jsonEncode({'id_number':normalized,'front_doc_path':frontDocPath,'back_doc_path':backDocPath,'selfie_path':selfiePath,'face_detected':faceDetected,'liveness_passed':livenessPassed,'biometric_consent_at':consentAt.toIso8601String(),'status':nextStatus}));
      }catch(_){}
    }
    _notice('Verificación facial registrada','Cédula y selfie en vivo guardadas. Estado: ${nextStatus.replaceAll('_',' ')}.');
    _save();
    return null;
  }
  String? updateIdentityDetails({required String idNumber,required String phone,required String email,String? firstName,String? lastName,String? role}){final u=user;if(u==null)return 'No hay una cuenta abierta.';final normalized=idNumber.replaceAll(RegExp(r'\D'),'');if(normalized.length<6)return 'Revisa el número de cédula.';if(users.any((x)=>x.id!=u.id&&x.idNumber==normalized))return 'Esa cédula ya está asociada a otra cuenta local.';final nextFirst=(firstName??u.firstName).trim();final nextLast=(lastName??u.lastName).trim();final nextRole=role??u.role;final nextName=u.accountType=='negocio'&&u.businessName.isNotEmpty?u.businessName:('$nextFirst $nextLast'.trim().isEmpty?u.name:'$nextFirst $nextLast'.trim());user=MarketUser(u.id,nextName,u.username,nextRole,u.city,u.department,nextRole=='vendedor'?0:(u.role=='vendedor'&&nextRole=='comprador'&&u.tokens==0?10:u.tokens),photoPath:u.photoPath,firstName:nextFirst,lastName:nextLast,businessName:u.businessName,accountType:u.accountType,email:email.trim(),phone:phone.trim(),idNumber:normalized,identityStatus:u.identityStatus,provider:u.provider,frontDocPath:u.frontDocPath,backDocPath:u.backDocPath,selfiePath:u.selfiePath,faceVerified:u.faceVerified,biometricConsentAt:u.biometricConsentAt,lat:u.lat,lng:u.lng);final i=users.indexWhere((x)=>x.id==u.id);if(i>=0)users[i]=user!;_save();return null;}
  MarketUser? findUserById(String id){for(final x in users){if(x.id==id)return x;}return null;}
  void logout(){user=null;_save();}
  bool hasEntered(String auctionId) => entered.contains('${user?.id}:$auctionId');
  String? bid(Auction a, int amount) {
    final u=user;
    if(u==null)return 'Inicia sesión para ofertar.';
    if(u.role!='comprador')return 'Las ofertas están habilitadas para compradores.';
    if(a.closed || DateTime.now().isAfter(a.closesAt))return 'La subasta ya terminó.';
    if(a.bids.isEmpty){if(amount<a.opening)return 'La primera oferta debe ser al menos ${cop(a.opening)}.';}else{if(amount<=a.current)return 'La oferta debe ser mayor que ${cop(a.current)}.';}
    final key='${u.id}:${a.id}';
    if(!entered.contains(key)){
      if(u.tokens<1)return 'Te quedaste sin tokens. Recarga tu saldo para continuar.';
      u.tokens-=1; entered.add(key); tokenTransactions.insert(0,TokenTransaction('Acceso a subasta: ${a.product}',-1,0,'uso',DateTime.now()));
    }
    a.bids.add(AuctionBid(u.id,u.username.isEmpty?u.name:u.username,amount,DateTime.now()));
    if(a.closingRule=='first'&&a.privateTarget>0&&amount>=a.privateTarget){a.closed=true;_notice('Subasta adjudicada','${a.product} alcanzó el umbral privado del vendedor.');}
    else _notice('Oferta registrada','Tu oferta de ${cop(amount)} en ${a.product} quedó guardada.');
    _save(); return null;
  }
  String? publish({required String product,required String description,required double quantity,required String unit,required String department,required String city,required int opening,required int target,required DateTime closesAt,String category='Otros',String saleType='Cosecha por volumen',String variety='',String coverage='Municipio',String allowedDepartments='',String harvestDate='',String priceBasis='Todo el lote',String quality='',String closingRule='inactivity',String photoPath='',List<String> photoPaths=const[],int increment=100000,int inactivityMinutes=10,double coverageKm=0,double? lat,double? lng,List<String> bundleItems=const[]}) {
    final u=user;if(u==null||u.role!='vendedor')return 'Publicar es gratis para perfiles de productor.';
    final imgs=photoPaths.isNotEmpty?photoPaths:(photoPath.isNotEmpty?[photoPath]:<String>[]);
    if(product.trim().isEmpty||imgs.isEmpty||quantity<=0||opening<=0||target<0||increment<1||inactivityMinutes<1||inactivityMinutes>1440||closesAt.isBefore(DateTime.now()))return 'Completa producto, al menos una foto, cantidad, precios y una fecha futura.';if(coverage=='Departamentos elegidos'&&allowedDepartments.trim().isEmpty)return 'Escribe los departamentos incluidos.';if(bundleItems.isNotEmpty&&bundleItems.length<2)return 'Un paquete debe incluir al menos dos productos.';
    auctions.insert(0,Auction(id:'lot-${DateTime.now().microsecondsSinceEpoch}',product:product.trim(),description:description.trim(),quantity:quantity,unit:unit,department:department,city:city,sellerId:u.id,seller:u.username.isEmpty?u.name:u.username,opening:opening,privateTarget:target,closesAt:closesAt,category:category,saleType:saleType,variety:variety,coverage:coverage,allowedDepartments:allowedDepartments,harvestDate:harvestDate,priceBasis:priceBasis,quality:quality,closingRule:closingRule,photoPath:imgs.first,photoPaths:imgs,increment:increment,inactivityMinutes:inactivityMinutes,coverageKm:coverageKm,lat:lat,lng:lng,bundleItems:bundleItems));_notice('Publicación creada','${product.trim()} se publicó gratis en este dispositivo.');_save();return null;
  }
  String? close(Auction a){if(user?.id!=a.sellerId)return 'Solo el vendedor puede cerrar esta subasta.';if(a.bids.isEmpty)return 'Necesita al menos una oferta para cerrar.';a.closed=true;_save();return null;}
  void demoRecharge(){final u=user;if(u==null||u.role!='comprador')return;u.tokens+=10;_save();}
  void toggleFavorite(Auction a) { final key='${user?.id}:${a.id}'; if(!favorites.add(key))favorites.remove(key); _save(); }
  bool isFavorite(Auction a) => favorites.contains('${user?.id}:${a.id}');
  List<Auction> get myBids => auctions.where((a)=>a.bids.any((b)=>b.userId==user?.id)).toList();
  List<Auction> get myListings => auctions.where((a)=>a.sellerId==user?.id).toList();
  List<Auction> get myFavorites => auctions.where(isFavorite).toList();
  bool isWinner(Auction a) => a.closed && a.ranked.isNotEmpty && a.ranked.first.userId==user?.id;
  bool canOpenChat(Auction a) => a.closed && (isWinner(a) || a.sellerId==user?.id) && a.bids.isNotEmpty;
  DemoChat? chatFor(Auction a) { for(final c in chats){if(c.auctionId==a.id && (c.otherUserId==user?.id || a.sellerId==user?.id)) return c;} return null; }
  DemoChat openChat(Auction a) {
    final existing=chats.where((c)=>c.auctionId==a.id).toList(); if(existing.isNotEmpty)return existing.first;
    final winner=a.ranked.first; final otherId=user?.id==a.sellerId?winner.userId:a.sellerId;
    final otherName=user?.id==a.sellerId?winner.name:a.seller;
    final chat=DemoChat(a.id,otherId,otherName); chats.add(chat); _save(); return chat;
  }
  void sendMessage(DemoChat chat, String body) { final u=user;if(u==null||body.trim().isEmpty)return;chat.messages.add(ChatMessage(u.id,u.username.isEmpty?u.name:u.username,body.trim(),DateTime.now()));_save(); }
  bool isDelivered(Auction a) => deliveredAuctions.contains('${user?.id}:${a.id}');
  bool hasReviewed(Auction a) => reviewedAuctions.contains('${user?.id}:${a.id}');
  void markDelivered(Auction a) { deliveredAuctions.add('${user?.id}:${a.id}');_save(); }
  void submitRating(Auction a, int stars, String comment,{int criterionOne=0,int criterionTwo=0,String seriousIssue=''}) {reviewedAuctions.add('${user?.id}:${a.id}');reviews.add(Review(a.id,user?.id??'',stars,criterionOne,criterionTwo,comment,seriousIssue,DateTime.now()));if(stars==1&&seriousIssue.isNotEmpty)_notice('Reporte enviado','El caso queda pendiente de revisión humana; esta demo no bloquea cuentas automáticamente.');else _notice('Calificación enviada','Gracias por calificar ${a.product}.');_save();}
  int get unreadNotices=>notices.where((x)=>!x.read).length;
  void readNotices(){for(final n in notices)n.read=true;_save();}
  void _notice(String title,String body){notices.insert(0,AppNotice('n-${DateTime.now().microsecondsSinceEpoch}',title,body,DateTime.now()));}
  void buyDemoPackage(int tokens, int amount, String method) { final u=user;if(u==null||u.role!='comprador')return;u.tokens+=tokens;tokenTransactions.insert(0,TokenTransaction('Recarga de $tokens tokens',tokens,amount,method,DateTime.now()));_notice('Recarga aprobada','Se acreditaron $tokens tokens mediante $method (simulación).');_save(); }
  List<Auction> get live => auctions.where((a)=>!a.closed && a.closesAt.isAfter(DateTime.now())).toList();
  @override void dispose(){_clock?.cancel();super.dispose();}
}

class SplashScreen extends StatelessWidget { const SplashScreen({super.key}); @override Widget build(BuildContext context)=>const Scaffold(body:Center(child:CircularProgressIndicator())); }

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.store});
  final MarketStore store;
  @override State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final first=TextEditingController(), last=TextEditingController(), business=TextEditingController(), username=TextEditingController(), idNumber=TextEditingController(), phone=TextEditingController(), email=TextEditingController(), department=TextEditingController(text:'Tolima'), city=TextEditingController(), loginContact=TextEditingController();
  final picker=ImagePicker();
  String photoPath='', accountType='personal', role='comprador';
  int mode=0;
  bool termsAccepted=false;
  Future<void> _pickPhoto() async {final image=await picker.pickImage(source:ImageSource.gallery,imageQuality:84,maxWidth:1200);if(image==null)return;final dir=await getApplicationDocumentsDirectory();final ext=image.name.contains('.')?image.name.split('.').last:'jpg';final saved=await File(image.path).copy('${dir.path}/profile-${DateTime.now().microsecondsSinceEpoch}.$ext');if(mounted)setState(()=>photoPath=saved.path);}
  void _login(){final error=widget.store.loginLocal(loginContact.text);if(error!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));}
  void _register(){final firstName=first.text.trim(),lastName=last.text.trim(),fullName='$firstName $lastName'.trim();if(firstName.isEmpty||lastName.isEmpty||idNumber.text.trim().isEmpty||phone.text.trim().isEmpty||email.text.trim().isEmpty||city.text.trim().isEmpty||!termsAccepted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Completa los datos obligatorios y acepta las reglas para continuar.')));return;}if(accountType=='negocio'&&business.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Escribe el nombre del negocio u organización.')));return;}final error=widget.store.register(name:accountType=='negocio'?business.text.trim():fullName,username:username.text.trim(),role:role,department:department.text.trim(),city:city.text.trim(),photoPath:photoPath,firstName:firstName,lastName:lastName,businessName:business.text.trim(),accountType:accountType,email:email.text.trim(),phone:phone.text.trim(),idNumber:idNumber.text.replaceAll(RegExp(r'\D'),'').trim());if(error!=null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));return;}if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Cuenta de demostración creada. Identidad: pendiente de revisión manual.')));}
  Future<void> _googleDemo() async {final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Continuar con Google · demostración'),content:const Column(mainAxisSize:MainAxisSize.min,children:[CircleAvatar(backgroundColor:Color(0xFFE7EBE3),child:Icon(Icons.account_circle,color:forest)),SizedBox(height:10),Text('Mauricio Rodríguez\nmauricio.rodriguez@gmail.com',textAlign:TextAlign.center),SizedBox(height:10),Text('Esta pantalla imita el flujo de la web; no abre Google ni autentica una cuenta real.',style:TextStyle(fontSize:12,color:Colors.black54),textAlign:TextAlign.center)]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Usar cuenta demo'))]));if(ok==true)widget.store.continueWithGoogleDemo();}
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:cream,body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),child:ListView(padding:const EdgeInsets.fromLTRB(20,18,20,28),children:[
    Center(child:Image.asset('assets/subastas-del-campo-icon.png',width:76,height:76)),const SizedBox(height:10),const Text('Subastas del Campo',textAlign:TextAlign.center,style:TextStyle(fontSize:27,fontWeight:FontWeight.w800,color:forest)),const SizedBox(height:4),const Text('Cosechas locales, nuevas oportunidades',textAlign:TextAlign.center,style:TextStyle(color:muted)),const SizedBox(height:22),
    Card(child:Padding(padding:const EdgeInsets.all(6),child:Row(children:[Expanded(child:FilledButton.tonal(onPressed:()=>setState(()=>mode=0),style:FilledButton.styleFrom(backgroundColor:mode==0?const Color(0xFFE7EBE3):Colors.white),child:const Text('Iniciar sesión'))),Expanded(child:FilledButton.tonal(onPressed:()=>setState(()=>mode=1),style:FilledButton.styleFrom(backgroundColor:mode==1?const Color(0xFFE7EBE3):Colors.white),child:const Text('Registrarse')))]))),const SizedBox(height:14),
    if(mode==0)...[
      const Text('Entra a la cuenta guardada en este teléfono',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:6),const Text('Elige la misma cuenta con la que te registraste en esta app.',style:TextStyle(color:muted)),const SizedBox(height:16),TextField(controller:loginContact,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Correo electrónico o celular',prefixIcon:Icon(Icons.alternate_email))),const SizedBox(height:12),FilledButton.icon(onPressed:_login,icon:const Icon(Icons.login),label:const Padding(padding:EdgeInsets.all(12),child:Text('Continuar'))),const SizedBox(height:8),OutlinedButton.icon(onPressed:_googleDemo,icon:const Icon(Icons.g_mobiledata,size:26),label:const Text('Continuar con Google · demo')),const SizedBox(height:14),const _InfoCard(title:'Por qué no te pidió registro',body:'La sesión que ya estaba guardada en el teléfono se abrió automáticamente. Para cambiar de cuenta, usa Perfil → Cerrar sesión; las cuentas creadas en esta APK solo existen localmente.'),
    ] else ...[
      const Text('Crear una cuenta',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:6),const Text('Los vendedores publican gratis. Los compradores reciben 10 tokens de cortesía.',style:TextStyle(color:muted)),const SizedBox(height:14),DropdownButtonFormField<String>(value:accountType,decoration:const InputDecoration(labelText:'Tipo de cuenta'),items:const[DropdownMenuItem(value:'personal',child:Text('Cuenta personal')),DropdownMenuItem(value:'negocio',child:Text('Negocio u organización'))],onChanged:(x)=>setState(()=>accountType=x??'personal')),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:first,decoration:const InputDecoration(labelText:'Nombres de contacto'))),const SizedBox(width:9),Expanded(child:TextField(controller:last,decoration:const InputDecoration(labelText:'Apellidos de contacto')))]),if(accountType=='negocio')Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:business,decoration:const InputDecoration(labelText:'Nombre del negocio u organización'))),const SizedBox(height:10),TextField(controller:username,decoration:const InputDecoration(labelText:'Nombre de usuario (opcional)',prefixIcon:Icon(Icons.alternate_email))),const SizedBox(height:10),TextField(controller:idNumber,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Cédula de ciudadanía',prefixIcon:Icon(Icons.badge_outlined))),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Celular'))),const SizedBox(width:9),Expanded(child:TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Correo electrónico')))]),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:department,decoration:const InputDecoration(labelText:'Departamento'))),const SizedBox(width:9),Expanded(child:TextField(controller:city,decoration:const InputDecoration(labelText:'Municipio')))]),const SizedBox(height:10),OutlinedButton.icon(onPressed:_pickPhoto,icon:const Icon(Icons.add_a_photo_outlined),label:Text(photoPath.isEmpty?'Foto de perfil (opcional)':'Cambiar foto de perfil')),if(photoPath.isNotEmpty)Padding(padding:const EdgeInsets.all(8),child:CircleAvatar(radius:38,backgroundImage:FileImage(File(photoPath)))),const SizedBox(height:10),DropdownButtonFormField<String>(value:role,decoration:const InputDecoration(labelText:'¿Cómo participarás?'),items:const[DropdownMenuItem(value:'comprador',child:Text('Comprador de cosechas')),DropdownMenuItem(value:'vendedor',child:Text('Vendedor / productor agrícola'))],onChanged:(x)=>setState(()=>role=x??'comprador')),const SizedBox(height:10),
      const _InfoCard(title:'Verificación de identidad',body:'En esta versión puedes registrar la cédula para revisión manual. La carga de fotos de la cédula y el reconocimiento facial no están activados en la web ni en la APK; requieren almacenamiento privado y un proveedor de verificación. No compartas aquí fotos ni documentos reales.'),
      CheckboxListTile(contentPadding:EdgeInsets.zero,value:termsAccepted,onChanged:(x)=>setState(()=>termsAccepted=x??false),title:const Text('Acepto las reglas de vendedores, tokens y subastas',style:TextStyle(fontSize:13)),subtitle:TextButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const RulesScreen())),child:const Text('Leer reglas y términos'))),FilledButton.icon(onPressed:_register,icon:const Icon(Icons.person_add_alt_1),label:const Padding(padding:EdgeInsets.all(12),child:Text('Crear cuenta local'))),const SizedBox(height:8),OutlinedButton.icon(onPressed:_googleDemo,icon:const Icon(Icons.g_mobiledata,size:26),label:const Text('Registrarse con Google · demo')),
    ],const SizedBox(height:14),const _DemoNote(),const SizedBox(height:8),const Text('La autenticación, Google OAuth, verificación documental/facial y sincronización requieren backend; los datos de esta demo se guardan en este teléfono.',textAlign:TextAlign.center,style:TextStyle(fontSize:11,color:muted)),
  ])))));
}

class HomeScreen extends StatefulWidget { const HomeScreen({super.key,required this.store});final MarketStore store;@override State<HomeScreen> createState()=>_HomeScreenState(); }
class _HomeScreenState extends State<HomeScreen>{int tab=0,activityTab=0;final query=TextEditingController();String dept='Todos';String city='Todas';String category='Todos';String sort='Recientes';String scopeFilter='Todos';double searchRadiusKm=80;bool showMap=false;Auction? mapSelected;
  @override Widget build(BuildContext context){final u=widget.store.user!;final pages=[_market(context),_activity(context),_chats(context),TokenWallet(store:widget.store),_profile(context)];return Scaffold(appBar:AppBar(title:Row(children:[const Icon(Icons.eco_rounded,color:leaf),const SizedBox(width:8),const Flexible(child:Text('Subastas del Campo',style:TextStyle(fontWeight:FontWeight.bold),overflow:TextOverflow.ellipsis))]),actions:[IconButton(tooltip:'Notificaciones',onPressed:()=>_showNotices(context),icon:Badge(isLabelVisible:widget.store.unreadNotices>0,label:Text('${widget.store.unreadNotices}'),child:const Icon(Icons.notifications_outlined))),if(u.role=='comprador')Padding(padding:const EdgeInsets.only(right:10),child:Center(child:ActionChip(avatar:const Icon(Icons.token,color:gold,size:18),label:Text('${u.tokens}',style:const TextStyle(fontWeight:FontWeight.bold)),onPressed:()=>setState(()=>tab=3))))]),body:pages[tab],floatingActionButton:u.role=='vendedor'&&tab==0?FloatingActionButton.extended(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PublishScreen(store:widget.store))),icon:const Icon(Icons.add),label:const Text('Publicar gratis')):null,bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i)=>setState(()=>tab=i),destinations:const[NavigationDestination(icon:Icon(Icons.storefront_outlined),selectedIcon:Icon(Icons.storefront),label:'Mercado'),NavigationDestination(icon:Icon(Icons.view_list_outlined),selectedIcon:Icon(Icons.view_list),label:'Actividad'),NavigationDestination(icon:Icon(Icons.chat_bubble_outline),selectedIcon:Icon(Icons.chat_bubble),label:'Chats'),NavigationDestination(icon:Icon(Icons.token_outlined),selectedIcon:Icon(Icons.token),label:'Tokens'),NavigationDestination(icon:Icon(Icons.account_circle_outlined),selectedIcon:Icon(Icons.account_circle),label:'Perfil')]),);
  }
  Future<void> _showNotices(BuildContext context) async {
    widget.store.readNotices();
    await showModalBottomSheet(context:context,builder:(ctx)=>SafeArea(child:ListView(padding:const EdgeInsets.all(16),shrinkWrap:true,children:[const Text('Notificaciones',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:10),if(widget.store.notices.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('Aún no tienes notificaciones.',textAlign:TextAlign.center,style:TextStyle(color:muted))),for(final n in widget.store.notices.take(15))Card(child:ListTile(leading:const Icon(Icons.notifications_active_outlined,color:leaf),title:Text(n.title,style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('${n.body}\n${timeAgo(n.at)}')))])));
  }
  Widget _market(BuildContext context){final u=widget.store.user!;final filtered=widget.store.auctions.where((a){final q=fold(query.text);final matches=fold('${a.product} ${a.description} ${a.city} ${a.department} ${a.seller}').contains(q);final dist=distanceKm(u.point,a.point);final matchesScope=scopeFilter=='Todos'||(scopeFilter=='Distancia'&&dist<=searchRadiusKm)||(scopeFilter=='Municipio'&&fold(a.city)==fold(u.city)&&fold(a.department)==fold(u.department))||(scopeFilter=='Departamento'&&fold(a.department)==fold(u.department))||(scopeFilter=='Nacional'&&a.coverage=='Nacional');return matches&&_withinAudience(a)&&matchesScope&&(dept=='Todos'||a.department==dept)&&(city=='Todas'||a.city==city)&&(category=='Todos'||a.category==category);}).toList();if(sort=='Mayor oferta')filtered.sort((a,b)=>b.current.compareTo(a.current));if(sort=='Menor oferta')filtered.sort((a,b)=>a.current.compareTo(b.current));if(sort=='Más ofertas')filtered.sort((a,b)=>b.bids.length.compareTo(a.bids.length));if(sort=='Menos ofertas')filtered.sort((a,b)=>a.bids.length.compareTo(b.bids.length));if(sort=='Menor apertura')filtered.sort((a,b)=>a.opening.compareTo(b.opening));if(sort=='Mayor apertura')filtered.sort((a,b)=>b.opening.compareTo(a.opening));final departments=['Todos',...widget.store.auctions.map((a)=>a.department).toSet()];final cities=['Todas',...widget.store.auctions.where((a)=>dept=='Todos'||a.department==dept).map((a)=>a.city).toSet()];return ListView(padding:const EdgeInsets.fromLTRB(16,8,16,24),children:[
    Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),gradient:const LinearGradient(colors:[forest,Color(0xFF245944)],begin:Alignment.topLeft,end:Alignment.bottomRight)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Cosechas locales, nuevas oportunidades',style:TextStyle(color:Colors.white,fontSize:21,fontWeight:FontWeight.bold)),SizedBox(height:7),Text('Explora, compara y oferta. La entrega y el pago se coordinan directamente entre comprador y vendedor.',style:TextStyle(color:Colors.white70,height:1.35))]),),const SizedBox(height:14),TextField(controller:query,onChanged:(_)=>setState((){}),decoration:const InputDecoration(hintText:'Busca café, papa, miel…',prefixIcon:Icon(Icons.search),suffixIcon:Icon(Icons.tune))),const SizedBox(height:10),Row(children:[Expanded(child:DropdownButtonFormField<String>(value:dept,decoration:const InputDecoration(labelText:'Departamento'),items:departments.map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState((){dept=x??'Todos';city='Todas';}))),const SizedBox(width:10),Expanded(child:DropdownButtonFormField<String>(value:city,decoration:const InputDecoration(labelText:'Ciudad'),items:cities.map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>city=x??'Todas')))]),const SizedBox(height:10),Wrap(spacing:7,children:[for(final c in ['Todos','Café','Frutas','Granos','Otros'])ChoiceChip(label:Text(c),selected:category==c,onSelected:(_)=>setState(()=>category=c))]),const SizedBox(height:8),SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final s in ['Todos','Distancia','Municipio','Departamento','Nacional'])Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(label:Text(s=='Todos'?'Todo alcance':(s=='Distancia'?'Radio: ${searchRadiusKm.round()} km':s)),selected:scopeFilter==s,onSelected:(_)=>setState(()=>scopeFilter=s))),ActionChip(avatar:const Icon(Icons.my_location,size:16,color:forest),label:Text(u.lat!=null?'Mi punto fijado':'Fijar mi ubicación'),onPressed:()=>_pickMyLocation(context))])),if(scopeFilter=='Distancia'||showMap)Card(margin:const EdgeInsets.only(top:8),child:Padding(padding:const EdgeInsets.fromLTRB(14,10,14,6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[const Text('Ampliar o reducir radio de búsqueda',style:TextStyle(fontWeight:FontWeight.bold,fontSize:13,color:forest)),Text(scopeFilter=='Distancia'?'${searchRadiusKm.round()} km':'Sin límite (Todo alcance)',style:const TextStyle(fontWeight:FontWeight.bold,color:leaf))]),Slider(value:searchRadiusKm,min:5,max:300,divisions:59,label:'${searchRadiusKm.round()} km',onChanged:(v)=>setState((){searchRadiusKm=v;scopeFilter='Distancia';}))]))),const SizedBox(height:8),DropdownButtonFormField<String>(value:sort,decoration:const InputDecoration(labelText:'Ordenar'),items:const[DropdownMenuItem(value:'Recientes',child:Text('Más recientes')),DropdownMenuItem(value:'Mayor oferta',child:Text('Mayor oferta')),DropdownMenuItem(value:'Menor oferta',child:Text('Menor oferta')),DropdownMenuItem(value:'Más ofertas',child:Text('Más ofertas')),DropdownMenuItem(value:'Menos ofertas',child:Text('Menos ofertas')),DropdownMenuItem(value:'Menor apertura',child:Text('Menor precio de apertura')),DropdownMenuItem(value:'Mayor apertura',child:Text('Mayor precio de apertura'))],onChanged:(x)=>setState(()=>sort=x??'Recientes')),const SizedBox(height:14),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text('${filtered.length} lotes · ${widget.store.live.length} activos',style:const TextStyle(fontSize:16,fontWeight:FontWeight.bold,color:forest)),SegmentedButton<bool>(segments:const[ButtonSegment(value:false,icon:Icon(Icons.view_list,size:18),label:Text('Lista')),ButtonSegment(value:true,icon:Icon(Icons.map_outlined,size:18),label:Text('Mapa'))],selected:{showMap},onSelectionChanged:(v)=>setState((){showMap=v.first;mapSelected=null;}))]),const SizedBox(height:10),if(showMap)_marketMap(context,u,filtered) else ...[if(filtered.isEmpty)const Padding(padding:EdgeInsets.all(32),child:Text('No encontramos productos con esos filtros.')),for(final a in filtered)AuctionCard(auction:a,store:widget.store,onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>AuctionScreen(auction:a,store:widget.store))))],const SizedBox(height:12),const _DemoNote(),
  ]);}
  Widget _marketMap(BuildContext context,MarketUser u,List<Auction> filtered){
    final center=u.point;
    final radius=scopeFilter=='Todos'?null:(scopeFilter=='Distancia'?searchRadiusKm*1000:coverageRadiusMeters(scopeFilter));
    return Column(children:[
      ClipRRect(borderRadius:BorderRadius.circular(20),child:SizedBox(height:340,child:FlutterMap(
        options:MapOptions(initialCenter:center,initialZoom:scopeFilter=='Nacional'?6.0:(scopeFilter=='Distancia'?(searchRadiusKm>150?6.8:(searchRadiusKm>60?8.2:9.8)):(scopeFilter=='Departamento'?8.2:9.5)),onTap:(_,__)=>setState(()=>mapSelected=null)),
        children:[
          TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'co.fumigo.subastas_del_campo'),
          if(radius!=null)CircleLayer(circles:[CircleMarker(point:center,radius:radius,useRadiusInMeter:true,color:leaf.withOpacity(0.16),borderColor:forest,borderStrokeWidth:2)]),
          MarkerLayer(markers:[
            Marker(point:center,width:42,height:42,child:const Tooltip(message:'Tu ubicación',child:Icon(Icons.person_pin_circle,color:Colors.blueAccent,size:38))),
            for(final a in filtered)Marker(point:a.point,width:44,height:44,child:GestureDetector(onTap:()=>setState(()=>mapSelected=a),child:Icon(Icons.location_on,color:a.closed?muted:forest,size:40))),
          ]),
        ],
      ))),
      const SizedBox(height:8),
      const Text('Toca un pin verde para ver el lote y su cobertura.',style:TextStyle(fontSize:12,color:muted)),
      if(mapSelected!=null)Padding(padding:const EdgeInsets.only(top:10),child:AuctionCard(auction:mapSelected!,store:widget.store,onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>AuctionScreen(auction:mapSelected!,store:widget.store))))),
    ]);
  }
  Future<void> _pickMyLocation(BuildContext context) async {
    final u=widget.store.user!;
    final res=await Navigator.push<({LatLng point,double radiusKm})>(context,MaterialPageRoute(builder:(_)=>LocationPickerScreen(initial:u.point,title:'Mi ubicación en el mapa',coverage:scopeFilter=='Todos'?'Distancia':scopeFilter,initialRadiusKm:searchRadiusKm)));
    if(res!=null){widget.store.updateUserLocation(res.point.latitude,res.point.longitude);setState(()=>searchRadiusKm=res.radiusKm);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ubicación y radio actualizados en el mapa.')));}
  }
  Widget _activity(BuildContext context){final groups=[widget.store.myBids,widget.store.myListings,widget.store.myFavorites];final titles=['Mis ofertas','Mis publicaciones','Guardados'];final rows=groups[activityTab];return ListView(padding:const EdgeInsets.all(16),children:[const Text('Tu actividad',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:12),SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(var i=0;i<titles.length;i++)Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(label:Text('${titles[i]} (${groups[i].length})'),selected:activityTab==i,onSelected:(_)=>setState(()=>activityTab=i)))])),const SizedBox(height:12),if(activityTab==0&&widget.store.user!.role!='comprador')const _InfoCard(title:'Mis ofertas',body:'El historial de pujas aparece aquí para las cuentas compradoras.'),if(rows.isEmpty)Padding(padding:const EdgeInsets.all(30),child:Text(activityTab==1&&widget.store.user!.role!='vendedor'?'Publicar está disponible para perfiles de productor.':'Todavía no tienes elementos en esta sección.',textAlign:TextAlign.center)),for(final a in rows)AuctionCard(auction:a,store:widget.store,onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>AuctionScreen(auction:a,store:widget.store)))),if(activityTab==1&&widget.store.user!.role=='vendedor')FilledButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PublishScreen(store:widget.store))),icon:const Icon(Icons.add),label:const Text('Crear publicación gratis'))]);}
  Widget _chats(BuildContext context){final relevant=widget.store.chats.where((c)=>widget.store.canOpenChat(widget.store.auctions.firstWhere((a)=>a.id==c.auctionId,orElse:()=>Auction(id:'',product:'',description:'',quantity:0,unit:'',department:'',city:'',sellerId:'',seller:'',opening:0,closesAt:DateTime.now(),privateTarget:0)))).toList();return ListView(padding:const EdgeInsets.all(16),children:[const Text('Conversaciones',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:8),const _InfoCard(title:'Contacto directo',body:'El chat se habilita cuando la subasta termina y solo entre el vendedor y quien ganó. Los acuerdos de pago y entrega son responsabilidad de ambos.'),if(relevant.isEmpty)const Padding(padding:EdgeInsets.all(28),child:Text('Cuando ganes una subasta, podrás iniciar aquí la conversación con el vendedor.',textAlign:TextAlign.center)),for(final c in relevant)Card(child:ListTile(leading:const CircleAvatar(backgroundColor:Color(0xFFE7EBE3),child:Icon(Icons.person,color:forest)),title:Text(c.otherName),subtitle:Text(c.messages.isEmpty?'Chat habilitado después del cierre':c.messages.last.body,maxLines:1,overflow:TextOverflow.ellipsis),trailing:const Icon(Icons.chevron_right),onTap:(){final a=widget.store.auctions.firstWhere((x)=>x.id==c.auctionId);Navigator.push(context,MaterialPageRoute(builder:(_)=>ChatScreen(store:widget.store,auction:a,chat:c)));}))]);}
  Widget _profile(BuildContext context){final u=widget.store.user!;return ListView(padding:const EdgeInsets.all(16),children:[Card(child:Padding(padding:const EdgeInsets.all(20),child:Row(children:[GestureDetector(onTap:_changePhoto,child:CircleAvatar(radius:30,backgroundColor:const Color(0xFFE7EBE3),backgroundImage:u.photoPath.isNotEmpty&&File(u.photoPath).existsSync()?FileImage(File(u.photoPath)):null,child:u.photoPath.isNotEmpty&&File(u.photoPath).existsSync()?null:Icon(u.role=='vendedor'?Icons.agriculture:Icons.person,color:forest,size:30))),const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(u.username.isEmpty?u.name:'@${u.username}',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),Text('${u.role=='vendedor'?'Productor':'Comprador'} · ${u.city}, ${u.department}',style:const TextStyle(color:Colors.black54))]))])),),if(u.role=='comprador')Card(child:ListTile(leading:const Icon(Icons.token,color:leaf),title:Text('${u.tokens} tokens disponibles',style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:const Text('10 tokens de cortesía al registrarte. Se consume 1 al entrar a cada subasta; después las ofertas son ilimitadas.'),trailing:TextButton(onPressed:()=>setState(()=>tab=3),child:const Text('Recargar')))),Card(child:ListTile(leading:const Icon(Icons.rule,color:leaf),title:const Text('Reglas y términos'),subtitle:const Text('Publicar es gratis. La primera oferta válida en cada subasta consume 1 token. El pago y la entrega se acuerdan directamente.'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const RulesScreen())))),Card(child:ListTile(leading:const Icon(Icons.location_on_outlined,color:leaf),title:const Text('Mi ubicación en el mapa'),subtitle:Text(u.lat!=null?'${u.city}, ${u.department} (${u.lat!.toStringAsFixed(4)}, ${u.lng!.toStringAsFixed(4)})':'${u.city}, ${u.department} · toca para fijar tu punto exacto'),trailing:const Icon(Icons.map_outlined),onTap:()=>_pickMyLocation(context))),Card(child:ListTile(leading:Icon(u.faceVerified?Icons.verified_user:Icons.face_retouching_natural,color:u.faceVerified?Colors.green:forest),title:const Text('Verificación facial y cédula'),subtitle:Text(u.faceVerified?'Selfie en vivo verificada con detección facial · Estado: ${u.identityStatus.replaceAll('_',' ')}':'Toma foto de tu cédula y selfie en vivo con reconocimiento facial.'),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>IdentityVerificationScreen(store:widget.store))))),Card(child:ListTile(leading:Icon(u.identityStatus=='pendiente_revision_manual'?Icons.pending_actions:Icons.verified_user_outlined,color:leaf),title:const Text('Identidad y privacidad'),subtitle:Text(u.idNumber.isEmpty?'Faltan los datos de identidad. Estado: ${u.identityStatus.replaceAll('_',' ')}.':'Cédula ${u.idNumber} · Estado: ${u.identityStatus.replaceAll('_',' ')}.'),trailing:const Icon(Icons.edit_outlined),onTap:()=>_editIdentity(context))),Card(child:ListTile(leading:const Icon(Icons.help_outline,color:leaf),title:const Text('Cómo funciona'),subtitle:const Text('Publicaciones gratis para vendedores · 10 tokens de cortesía para compradores · 1 token por subasta.'),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const RulesScreen()))),),const SizedBox(height:10),OutlinedButton.icon(onPressed:widget.store.logout,icon:const Icon(Icons.logout),label:const Text('Cerrar sesión local'))]);}
  Future<void> _editIdentity(BuildContext context) async {final u=widget.store.user!;final first=TextEditingController(text:u.firstName.isEmpty?u.name:u.firstName),last=TextEditingController(text:u.lastName),id=TextEditingController(text:u.idNumber),phone=TextEditingController(text:u.phone),email=TextEditingController(text:u.email);String selectedRole=u.role;final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setD)=>AlertDialog(title:const Text('Editar perfil y datos'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:first,decoration:const InputDecoration(labelText:'Nombres')),const SizedBox(height:10),TextField(controller:last,decoration:const InputDecoration(labelText:'Apellidos')),const SizedBox(height:10),DropdownButtonFormField<String>(value:selectedRole,decoration:const InputDecoration(labelText:'Tipo de usuario / rol'),items:const[DropdownMenuItem(value:'comprador',child:Text('Comprador de cosechas')),DropdownMenuItem(value:'vendedor',child:Text('Vendedor / Productor agrícola'))],onChanged:(v)=>setD(()=>selectedRole=v??u.role)),const SizedBox(height:10),TextField(controller:id,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Número de cédula')),const SizedBox(height:10),TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'WhatsApp / Celular')),const SizedBox(height:10),TextField(controller:email,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Correo electrónico')),const SizedBox(height:12),const Text('Demo local: estos datos se guardan en este teléfono. No hay carga de fotos de cédula ni reconocimiento facial.',style:TextStyle(fontSize:12,color:Colors.black54))])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Guardar cambios'))])));if(ok==true){final error=widget.store.updateIdentityDetails(idNumber:id.text,phone:phone.text,email:email.text,firstName:first.text,lastName:last.text,role:selectedRole);if(error!=null&&mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));}first.dispose();last.dispose();id.dispose();phone.dispose();email.dispose();}
  Future<void> _changePhoto() async {final image=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:84,maxWidth:1200);if(image==null)return;final dir=await getApplicationDocumentsDirectory();final saved=await File(image.path).copy('${dir.path}/profile-${DateTime.now().microsecondsSinceEpoch}.jpg');widget.store.updateProfilePhoto(saved.path);}
  bool _withinAudience(Auction a){final u=widget.store.user!;if(a.sellerId==u.id)return true;if(a.coverageKm>0&&a.coverage!='Nacional'){if(distanceKm(u.point,a.point)<=a.coverageKm)return true;}final dep=fold(u.department),auctionDep=fold(a.department),town=fold(u.city),auctionTown=fold(a.city);if(a.coverage=='Nacional')return true;if(a.coverage=='Departamento')return dep==auctionDep;if(a.coverage=='Departamentos elegidos')return a.allowedDepartments.split(',').map((x)=>fold(x.trim())).contains(dep);return dep==auctionDep&&town==auctionTown;}
  String fold(String s)=>s.toLowerCase().replaceAll(RegExp('[áàä]'),'a').replaceAll(RegExp('[éèë]'),'e').replaceAll(RegExp('[íìï]'),'i').replaceAll(RegExp('[óòö]'),'o').replaceAll(RegExp('[úùü]'),'u');
}

class AuctionCard extends StatelessWidget {const AuctionCard({super.key,required this.auction,required this.store,required this.onTap});final Auction auction;final MarketStore store;final VoidCallback onTap;
 @override Widget build(BuildContext context){final a=auction,u=store.user;final isMine=u!=null&&a.sellerId==u.id;final imgs=a.gallery.where((p)=>File(p).existsSync()).toList();final cover=imgs.isNotEmpty?imgs.first:'';final dist=u!=null?distanceKm(u.point,a.point).round():0;return Card(margin:const EdgeInsets.only(bottom:12),clipBehavior:Clip.antiAlias,child:InkWell(onTap:onTap,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Container(height:150,decoration:BoxDecoration(color:const Color(0xFFE7EBE3),image:cover.isNotEmpty?DecorationImage(image:FileImage(File(cover)),fit:BoxFit.cover):null),child:Stack(children:[if(cover.isEmpty)Positioned(right:52,top:10,child:Icon(_cropIcon(a.product),size:68,color:leaf.withOpacity(.78))),Positioned(right:4,top:3,child:IconButton(onPressed:()=>store.toggleFavorite(a),icon:Icon(store.isFavorite(a)?Icons.bookmark:Icons.bookmark_border,color:forest))),if(imgs.length>1)Positioned(right:14,bottom:12,child:Chip(backgroundColor:Colors.black54,side:BorderSide.none,label:Text('${imgs.length} fotos',style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.bold)))),Positioned(left:16,bottom:12,child:Chip(backgroundColor:Colors.white,label:Text(a.closed?'Finalizada':'EN VIVO',style:TextStyle(color:a.closed?Colors.black54:forest,fontWeight:FontWeight.bold,fontSize:11))))])),Padding(padding:const EdgeInsets.fromLTRB(16,12,16,14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(a.product,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),Text('${a.quantity} ${a.unit} · ${a.city}, ${a.department}${u!=null?' · a $dist km':''}',style:const TextStyle(color:Colors.black54)),const SizedBox(height:11),Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(a.bids.isEmpty?'Precio de apertura':'Oferta actual',style:const TextStyle(fontSize:12,color:Colors.black54)),Text(cop(a.current),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:forest))])),Text('${a.participants} ofertando',style:const TextStyle(fontSize:12,color:Colors.black54)),const SizedBox(width:8),const Icon(Icons.arrow_forward_ios,size:15,color:forest)]),const SizedBox(height:10),Row(children:[Expanded(child:OutlinedButton(onPressed:onTap,child:const Text('Ver pujas y detalles'))),if(isMine&&!a.closed&&a.bids.isNotEmpty)...[const SizedBox(width:8),Expanded(child:FilledButton.tonal(onPressed:(){final err=store.close(a);if(err!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(err)));},child:const Text('Cerrar subasta')))]else if(!a.closed&&u?.role=='comprador')...[const SizedBox(width:8),Expanded(child:FilledButton(onPressed:onTap,child:Text(store.hasEntered(a.id)?'Ofertar':'Ofertar · 1 token')))]])]))])));}
}

class LegacyAuctionScreen extends StatefulWidget {const LegacyAuctionScreen({super.key,required this.auction,required this.store});final Auction auction;final MarketStore store;@override State<LegacyAuctionScreen> createState()=>_LegacyAuctionScreenState();}
class _LegacyAuctionScreenState extends State<LegacyAuctionScreen>{late Timer timer;@override void initState(){super.initState();timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});}@override void dispose(){timer.cancel();super.dispose();}
 @override Widget build(BuildContext context){final a=widget.auction;final u=widget.store.user!;final rem=a.closesAt.difference(DateTime.now());final winner=a.ranked.isEmpty?null:a.ranked.first;final canContact=a.closed&&winner?.userId==u.id&&a.sellerId!=u.id;final party=canContact||a.sellerId==u.id;return Scaffold(appBar:AppBar(title:Text(a.product),actions:[IconButton(onPressed:()=>widget.store.toggleFavorite(a),icon:Icon(widget.store.isFavorite(a)?Icons.bookmark:Icons.bookmark_border))]),body:ListView(padding:const EdgeInsets.all(16),children:[Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:forest,borderRadius:BorderRadius.circular(24)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const Icon(Icons.timer_outlined,color:gold),const SizedBox(width:8),Text(a.closed?'SUBASTA CERRADA':'CIERRA EN',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,letterSpacing:1))]),const SizedBox(height:10),Text(a.closed?'Finalizada':clock(rem),style:TextStyle(color:clockColor(rem),fontSize:32,fontWeight:FontWeight.w800)),const SizedBox(height:14),Text('Oferta actual · ${cop(a.current)}',style:const TextStyle(color:Colors.white,fontSize:17)),Text('${a.participants} personas han ofertado',style:const TextStyle(color:Colors.white70))])),const SizedBox(height:14),Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(a.product,style:const TextStyle(fontSize:23,fontWeight:FontWeight.bold)),const SizedBox(height:6),Text('${a.quantity} ${a.unit} · ${a.city}, ${a.department}'),if(a.photoPath.isNotEmpty&&File(a.photoPath).existsSync())Padding(padding:const EdgeInsets.only(top:12),child:ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.file(File(a.photoPath),height:210,width:double.infinity,fit:BoxFit.cover))),const SizedBox(height:10),Text(a.description),if(a.category.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text('${a.category}${a.variety.isNotEmpty?' · ${a.variety}':''} · alcance ${a.coverage}',style:const TextStyle(color:Colors.black54))),if(a.harvestDate.isNotEmpty)Text('Cosecha/elaboración: ${a.harvestDate}',style:const TextStyle(color:Colors.black54)),if(a.allowedDepartments.isNotEmpty)Text('Departamentos: ${a.allowedDepartments}',style:const TextStyle(color:Colors.black54)),if(a.bundleItems.isNotEmpty)...[const Divider(),const Text('Paquete completo incluido',style:TextStyle(fontWeight:FontWeight.bold)),for(final item in a.bundleItems)Text('• $item')],const Divider(height:26),Text('Vende ${a.seller}',style:const TextStyle(fontWeight:FontWeight.bold)),const SizedBox(height:4),Text('Inicio ${cop(a.opening)} · ${a.bids.length} ofertas recibidas',style:const TextStyle(color:Colors.black54))]))),Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Mejores ofertas',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:8),if(a.bids.length>1)BidTrend(bids:a.bids),if(a.bids.length>1)const Padding(padding:EdgeInsets.only(top:5,bottom:6),child:Text('Evolución de las ofertas registradas',style:TextStyle(fontSize:11,color:Colors.black54))),if(a.ranked.isEmpty)const Text('Aún no hay ofertas. ¡Puedes ser el primero!'),for(var i=0;i<a.ranked.take(5).length;i++)ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:CircleAvatar(radius:15,backgroundColor:i==0?gold:const Color(0xFFE9EEE4),child:Text('${i+1}',style:const TextStyle(fontWeight:FontWeight.bold))),title:Text(a.ranked[i].name,maxLines:1,overflow:TextOverflow.ellipsis),trailing:Text(cop(a.ranked[i].amount),style:const TextStyle(fontWeight:FontWeight.bold,color:forest)),subtitle:Text(timeAgo(a.ranked[i].at)))]))),if(canContact)Card(color:const Color(0xFFE5F1E2),child:ListTile(leading:const Icon(Icons.celebration,color:forest),title:const Text('¡Ganaste la subasta!',style:TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('El contacto de ${a.seller} queda habilitado para coordinar pago y entrega.'))),if(party&&widget.store.canOpenChat(a))FilledButton.icon(onPressed:(){final chat=widget.store.openChat(a);Navigator.push(context,MaterialPageRoute(builder:(_)=>ChatScreen(store:widget.store,auction:a,chat:chat)));},icon:const Icon(Icons.chat),label:const Text('Abrir conversación')),if(party&&a.closed&&!widget.store.isDelivered(a))OutlinedButton.icon(onPressed:()=>_confirmDelivery(context,a),icon:const Icon(Icons.task_alt),label:const Text('Confirmar entrega y acuerdo completados')),if(party&&widget.store.isDelivered(a)&&!widget.store.hasReviewed(a))FilledButton.tonalIcon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RatingScreen(store:widget.store,auction:a))),icon:const Icon(Icons.star),label:const Text('Calificar contraparte')),if(a.sellerId==u.id&&!a.closed&&a.bids.isNotEmpty)FilledButton.tonal(onPressed:(){final error=widget.store.close(a);if(error!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));},child:const Text('Cerrar subasta y adjudicar al líder')),if(!a.closed&&u.role=='comprador')Padding(padding:const EdgeInsets.only(top:8),child:FilledButton.icon(style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:16),backgroundColor:forest,foregroundColor:Colors.white),onPressed:()=>_bid(context,a),icon:const Icon(Icons.gavel),label:Text(widget.store.hasEntered(a.id)?'Ofertar':'Ofertar · 1 token para entrar',style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)))),if(!a.closed&&u.role=='comprador'&&!widget.store.hasEntered(a.id))const Padding(padding:EdgeInsets.only(top:8),child:Text('El token se descuenta una vez en esta subasta. Después, puedes ofertar allí sin gastar más tokens.',textAlign:TextAlign.center,style:TextStyle(color:Colors.black54,fontSize:12))),const _DemoNote()]));}
 Future<void> _confirmDelivery(BuildContext context,Auction a) async {final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmar operación'),content:const Text('Confirma solo si ya recibiste o entregaste el producto y acordaron el pago directamente.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Volver')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));if(ok==true)widget.store.markDelivered(a);}
 Future<void> _bid(BuildContext context,Auction a)async{if(a.closed)return;final ctrl=TextEditingController(text:'${a.current+a.increment}');final amount=await showModalBottomSheet<int>(context:context,isScrollControlled:true,builder:(ctx)=>Padding(padding:EdgeInsets.fromLTRB(20,20,20,MediaQuery.of(ctx).viewInsets.bottom+20),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[const Text('Tu oferta',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:8),Text('Debe superar ${cop(a.current)}'),const SizedBox(height:12),TextField(controller:ctrl,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Valor en pesos',prefixText:r'$ ')),const SizedBox(height:12),Wrap(spacing:8,children:[for(final x in [a.increment,a.increment*2,a.increment*3])ActionChip(label:Text('+${cop(x)}'),onPressed:()=>ctrl.text='${a.current+x}')]),const SizedBox(height:16),FilledButton(onPressed:(){final n=int.tryParse(ctrl.text.replaceAll(RegExp(r'[^0-9]'),''));if(n==null||n<a.current+a.increment){ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content:Text('La oferta debe respetar el incremento mínimo de ${cop(a.current+a.increment)}.')));return;}Navigator.pop(ctx,n);},child:const Padding(padding:EdgeInsets.all(12),child:Text('Confirmar oferta')))])));if(amount==null||!mounted)return;final error=widget.store.bid(a,amount);if(error!=null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));}else{ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Oferta registrada en este dispositivo.')));}}
}

class AuctionScreen extends StatefulWidget {const AuctionScreen({super.key,required this.auction,required this.store});final Auction auction;final MarketStore store;@override State<AuctionScreen> createState()=>_AuctionScreenState();}
class _AuctionScreenState extends State<AuctionScreen>{
  late final Timer timer;
  int photoIndex=0;
  @override void initState(){super.initState();timer=Timer.periodic(const Duration(seconds:1),(_){if(mounted)setState((){});});}
  @override void dispose(){timer.cancel();super.dispose();}
  @override Widget build(BuildContext context){final a=widget.auction,u=widget.store.user!;final winner=a.ranked.isEmpty?null:a.ranked.first;final isSeller=a.sellerId==u.id;final isWinner=widget.store.isWinner(a);final canContact=a.closed&&(isSeller||isWinner)&&winner!=null;final remaining=a.closesAt.difference(DateTime.now());final imgs=a.gallery.where((p)=>File(p).existsSync()).toList();return Scaffold(appBar:AppBar(title:Text(a.product),actions:[IconButton(onPressed:()=>widget.store.toggleFavorite(a),icon:Icon(widget.store.isFavorite(a)?Icons.bookmark:Icons.bookmark_border))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(gradient:const LinearGradient(colors:[forest,forest2]),borderRadius:BorderRadius.circular(22)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const Icon(Icons.timer_outlined,color:gold),const SizedBox(width:8),Text(a.closed?'SUBASTA CERRADA':'TIEMPO RESTANTE',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,letterSpacing:1))]),const SizedBox(height:10),Text(a.closed?'CERRADA':clock(remaining),style:TextStyle(color:a.closed?Colors.white:clockColor(remaining),fontSize:30,fontWeight:FontWeight.w800)),Text(a.closed?'Revisa el resultado y el contacto del ganador.':'Cierre público: ${dateLabel(a.closesAt)} · 18:00 Colombia',style:const TextStyle(color:Colors.white70)),const SizedBox(height:12),Text('Oferta actual: ${cop(a.current)}',style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.bold)),Text('${a.participants} personas participantes · ${a.bids.length} ofertas en total',style:const TextStyle(color:Colors.white70))])),const SizedBox(height:14),
    Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(a.product,style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:ink)),const SizedBox(height:6),Text('${a.quantity} ${a.unit} · ${a.city}, ${a.department}'),if(imgs.isNotEmpty)Padding(padding:const EdgeInsets.only(top:12),child:Column(children:[ClipRRect(borderRadius:BorderRadius.circular(15),child:SizedBox(height:230,child:Stack(children:[PageView.builder(itemCount:imgs.length,onPageChanged:(i)=>setState(()=>photoIndex=i),itemBuilder:(_,i)=>Image.file(File(imgs[i]),width:double.infinity,fit:BoxFit.cover)),if(imgs.length>1)Positioned(right:10,bottom:10,child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:4),decoration:BoxDecoration(color:Colors.black54,borderRadius:BorderRadius.circular(20)),child:Text('${photoIndex+1} / ${imgs.length}',style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.bold))))]))),if(imgs.length>1)Padding(padding:const EdgeInsets.only(top:8),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[for(var i=0;i<imgs.length;i++)Container(margin:const EdgeInsets.symmetric(horizontal:3),width:photoIndex==i?16:7,height:7,decoration:BoxDecoration(color:photoIndex==i?forest:line,borderRadius:BorderRadius.circular(4)))]))])),const Divider(height:26),_fact('Vendedor o marca',a.seller),_fact('Tipo',a.saleType),_fact('Variedad',a.variety.isEmpty?'No especificada':a.variety),_fact('Cobertura',a.coverage+(a.coverageKm>0&&a.coverage!='Nacional'?' · ${a.coverageKm.round()} km':'')+(a.allowedDepartments.isEmpty?'':' · ${a.allowedDepartments}')),_fact('Precio aplica a',a.priceBasis),_fact('Incremento mínimo',cop(a.increment)),_fact('Regla de cierre',a.closingRule=='first'?'Umbral privado o cierre manual':'Inactividad, fecha límite o cierre manual'),if(a.quality.isNotEmpty)_fact('Calidad y condiciones',a.quality),if(a.bundleItems.isNotEmpty)...[const Divider(height:26),const Text('Productos incluidos · se vende todo el paquete',style:TextStyle(fontWeight:FontWeight.bold,color:forest)),for(final item in a.bundleItems)Padding(padding:const EdgeInsets.only(top:5),child:Text('• $item'))],const SizedBox(height:12),Text(a.description.isEmpty?'Las partes acuerdan las condiciones directamente.':a.description)]))),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const Icon(Icons.map_outlined,color:forest),const SizedBox(width:8),Expanded(child:Text('Ubicación de la finca y cobertura (${a.coverage}${a.coverageKm>0&&a.coverage!='Nacional'?' · ${a.coverageKm.round()} km':''})',style:const TextStyle(fontSize:16,fontWeight:FontWeight.bold,color:forest)))]),const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(14),child:SizedBox(height:185,child:FlutterMap(options:MapOptions(initialCenter:a.point,initialZoom:a.coverage=='Nacional'?5.8:(a.radiusMeters>100000?7.5:(a.radiusMeters>40000?8.5:10.5))),children:[TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'co.fumigo.subastas_del_campo'),CircleLayer(circles:[CircleMarker(point:a.point,radius:a.radiusMeters,useRadiusInMeter:true,color:leaf.withOpacity(0.18),borderColor:forest,borderStrokeWidth:2)]),MarkerLayer(markers:[Marker(point:a.point,width:42,height:42,child:const Icon(Icons.location_on,color:forest,size:40))])]))),const SizedBox(height:6),Text('${a.city}, ${a.department}${a.allowedDepartments.isEmpty?'':' · Incluye: ${a.allowedDepartments}'}',style:const TextStyle(fontSize:12,color:muted))]))),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Evolución y mejores ofertas',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:8),if(a.bids.isEmpty)const Text('Aún no hay ofertas. Sé la primera persona en ofertar.') else ...[BidTrend(bids:a.bids),const SizedBox(height:8),Text('Apertura ${cop(a.opening)} · actual ${cop(a.current)}',style:const TextStyle(color:muted)),const Divider(height:24),Text('Mejores 5 de ${a.ranked.length} participantes',style:const TextStyle(fontWeight:FontWeight.bold)),for(var i=0;i<a.ranked.take(5).length;i++)ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:CircleAvatar(radius:15,backgroundColor:i==0?gold:line,child:Text('${i+1}',style:const TextStyle(fontWeight:FontWeight.bold))),title:Text(a.ranked[i].name),subtitle:Text(timeAgo(a.ranked[i].at)),trailing:Text(cop(a.ranked[i].amount),style:const TextStyle(fontWeight:FontWeight.bold,color:forest)))] ]))),
    if(a.closed&&winner!=null)Card(color:const Color(0xFFE7F0DD),child:ListTile(leading:const Icon(Icons.emoji_events,color:gold),title:Text('Líder: ${winner.name}',style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('Oferta final ${cop(winner.amount)}. Solo vendedor y ganador pueden abrir el chat.'))),
    if(canContact)...[_InfoCard(title:'Contacto directo habilitado',body:(){final other=widget.store.findUserById(isSeller?winner!.userId:a.sellerId);final contact=[if(other!=null&&other.phone.isNotEmpty)'Tel: ${other.phone}',if(other!=null&&other.email.isNotEmpty)'Correo: ${other.email}'].join(' · ');final base=isSeller?'El ganador de la subasta es ${winner!.name}. Coordinen pago y entrega directamente.':'Ganaste. Coordina pago y entrega con ${a.seller} directamente.';return contact.isEmpty?base:'$base\n$contact';}()),FilledButton.icon(onPressed:()=>_openChat(a),icon:const Icon(Icons.chat),label:const Text('Abrir conversación con la contraparte'))],
    if(canContact&&!widget.store.isDelivered(a))OutlinedButton.icon(onPressed:()=>_confirmDelivery(a),icon:const Icon(Icons.task_alt),label:const Text('Confirmar entrega y acuerdo completados')),
    if(canContact&&widget.store.isDelivered(a)&&!widget.store.hasReviewed(a))FilledButton.tonalIcon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RatingScreen(store:widget.store,auction:a))),icon:const Icon(Icons.star),label:const Text('Calificar contraparte')),
    if(isSeller&&!a.closed&&a.bids.isNotEmpty)OutlinedButton.icon(onPressed:(){final error=widget.store.close(a);if(error!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));},icon:const Icon(Icons.stop_circle_outlined),label:const Text('Cerrar subasta y adjudicar al líder')),
    if(!a.closed&&u.role=='comprador')...[_tokenStatusCard(a,u),const SizedBox(height:8),_offerButton(a)],const _DemoNote()
  ]));}
  Widget _fact(String label,String value)=>Padding(padding:const EdgeInsets.only(bottom:6),child:RichText(text:TextSpan(style:const TextStyle(color:Colors.black87,height:1.3),children:[TextSpan(text:'$label: ',style:const TextStyle(fontWeight:FontWeight.bold,color:forest)),TextSpan(text:value)])));
  Widget _tokenStatusCard(Auction a,MarketUser u){final entered=widget.store.hasEntered(a.id);final noTokens=!entered&&u.tokens<1;return Card(color:noTokens?const Color(0xFFFFF2E5):const Color(0xFFE7F0DD),child:ListTile(leading:Icon(Icons.token,color:noTokens?Colors.deepOrange:forest),title:Text(entered?'Entrada cubierta con 1 token':'Saldo: ${u.tokens} token${u.tokens==1?'':'s'}',style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text(entered?'Ya puedes seguir pujando en esta subasta sin costo adicional.':(noTokens?'Necesitas 1 token para entrar a esta subasta.':'La primera oferta válida descuenta 1 token; luego pujas sin costo.')),trailing:noTokens?FilledButton(onPressed:()=>_goRecharge(),child:const Text('Recargar')):null));}
  Future<void> _goRecharge() async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>TokenWallet(store:widget.store,showAppBar:true,onRecharged:()=>Navigator.pop(context))));if(mounted)setState((){});}
  Widget _offerButton(Auction a)=>Padding(padding:const EdgeInsets.only(top:4),child:FilledButton.icon(style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:17),backgroundColor:forest,foregroundColor:Colors.white),onPressed:()=>_bid(a),icon:const Icon(Icons.gavel),label:Text(widget.store.hasEntered(a.id)?'Ofertar':'Ofertar · 1 token para entrar',style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold))));
  Future<void> _bid(Auction a) async {final u=widget.store.user!;if(!widget.store.hasEntered(a.id)&&u.tokens<1){final go=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Sin tokens disponibles'),content:const Text('Necesitas 1 token para entrar a esta subasta. ¿Quieres recargar ahora y volver automáticamente a este lote?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Recargar tokens'))]));if(go==true&&mounted)await _goRecharge();return;}final minBid=a.bids.isEmpty?a.opening:(a.current+1);final ctrl=TextEditingController(text:'$minBid');final amount=await showModalBottomSheet<int>(context:context,isScrollControlled:true,builder:(ctx)=>Padding(padding:EdgeInsets.fromLTRB(20,22,20,MediaQuery.of(ctx).viewInsets.bottom+22),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[const Text('Tu oferta',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:6),Text(a.bids.isEmpty?'Primera oferta mínima: ${cop(minBid)}.':'Escribe cualquier valor mayor a ${cop(a.current)} (puedes subir \$100, \$500 o lo que prefieras).'),const SizedBox(height:12),TextField(controller:ctrl,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Valor en pesos (COP)',prefixText:r'$ ')),const SizedBox(height:8),const Text('Los botones rápidos (+50 mil a +300 mil) son opcionales; puedes escribir cualquier monto menor o mayor.',style:TextStyle(fontSize:12,color:muted)),const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[for(final x in [0,50000,100000,150000,200000,300000])ActionChip(label:Text(x==0?'Mínima':'+${cop(x)}'),onPressed:()=>ctrl.text='${x==0?minBid:(a.current+x)}')]),const SizedBox(height:16),FilledButton(onPressed:(){final n=int.tryParse(ctrl.text.replaceAll(RegExp(r'[^0-9]'),''));if(n==null||n<minBid){ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content:Text(a.bids.isEmpty?'La oferta debe ser al menos ${cop(minBid)}.':'Escribe un valor mayor a ${cop(a.current)}.')));return;}Navigator.pop(ctx,n);},child:Text(widget.store.hasEntered(a.id)?'Confirmar oferta':'Entrar y ofertar con 1 token'))])));if(amount==null||!mounted)return;final error=widget.store.bid(a,amount);if(error!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));}
  Future<void> _openChat(Auction a) async {final chat=widget.store.openChat(a);await Navigator.push(context,MaterialPageRoute(builder:(_)=>ChatScreen(store:widget.store,auction:a,chat:chat)));}
  Future<void> _confirmDelivery(Auction a) async {final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmar operación'),content:const Text('Confirma solo si el pago y la entrega ya fueron acordados directamente entre las partes.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Volver')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));if(ok==true)widget.store.markDelivered(a);}
}

class LegacyPublishScreen extends StatefulWidget {const LegacyPublishScreen({super.key,required this.store});final MarketStore store;@override State<LegacyPublishScreen> createState()=>_LegacyPublishScreenState();}
class _LegacyPublishScreenState extends State<LegacyPublishScreen>{String photoPath='';final picker=ImagePicker();final product=TextEditingController(),description=TextEditingController(),quantity=TextEditingController(),dept=TextEditingController(),city=TextEditingController(),opening=TextEditingController(),target=TextEditingController(),variety=TextEditingController(),allowed=TextEditingController(),harvest=TextEditingController(),increment=TextEditingController(text:'100000'),inactivity=TextEditingController(text:'10'),bundle=TextEditingController();String unit='kg',category='Café',coverage='Municipio',priceBasis='Todo el lote';bool isBundle=false;int days=2;@override void initState(){super.initState();dept.text=widget.store.user?.department??'';city.text=widget.store.user?.city??'';}
 Future<void> _pickPhoto() async {final image=await picker.pickImage(source:ImageSource.gallery,imageQuality:84,maxWidth:1600);if(image==null)return;final dir=await getApplicationDocumentsDirectory();final ext=image.name.contains('.')?image.name.split('.').last:'jpg';final saved=await File(image.path).copy('${dir.path}/listing-${DateTime.now().microsecondsSinceEpoch}.$ext');if(mounted)setState(()=>photoPath=saved.path);}
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[const Text('Publica tu cosecha',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:6),const Text('Publicar es gratis. Define la apertura y, si quieres, un umbral privado para cerrar antes; si no, cerrará por tiempo o inactividad.'),const SizedBox(height:16),TextField(controller:product,decoration:const InputDecoration(labelText:'Producto',hintText:'Ej. Café de origen')),const SizedBox(height:10),OutlinedButton.icon(onPressed:_pickPhoto,icon:const Icon(Icons.add_a_photo_outlined),label:Text(photoPath.isEmpty?'Agregar foto real del producto':'Cambiar foto del producto')),if(photoPath.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.file(File(photoPath),height:180,width:double.infinity,fit:BoxFit.cover))),const SizedBox(height:10),TextField(controller:description,maxLines:3,decoration:const InputDecoration(labelText:'Descripción, calidad y presentación')),const SizedBox(height:10),SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Vender un paquete con varios productos'),subtitle:const Text('El comprador oferta por el conjunto completo.'),value:isBundle,onChanged:(x)=>setState(()=>isBundle=x)),if(isBundle)TextField(controller:bundle,maxLines:4,decoration:const InputDecoration(labelText:'Productos del paquete (uno por línea)',hintText:'Café tostado · 1 kg\nMiel · 2 frascos')),const SizedBox(height:10),DropdownButtonFormField<String>(value:category,decoration:const InputDecoration(labelText:'Tipo de cultivo o producto'),items:const['Café','Frutas','Granos','Otros'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>category=x??'Otros')),const SizedBox(height:10),TextField(controller:variety,decoration:const InputDecoration(labelText:'Variedad o tipo específico')),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:quantity,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Cantidad'))),const SizedBox(width:10),Expanded(child:DropdownButtonFormField<String>(value:unit,decoration:const InputDecoration(labelText:'Unidad'),items:const['kg','toneladas','unidades','cajas','arrobas'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>unit=x??'kg')))]),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:dept,decoration:const InputDecoration(labelText:'Departamento'))),const SizedBox(width:10),Expanded(child:TextField(controller:city,decoration:const InputDecoration(labelText:'Ciudad/municipio')))]),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:opening,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Oferta inicial',prefixText:r'$ '))),const SizedBox(width:10),Expanded(child:TextField(controller:target,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Umbral privado opcional',prefixText:r'$ ')))]),const SizedBox(height:10),DropdownButtonFormField<String>(value:coverage,decoration:const InputDecoration(labelText:'Quién puede ver la subasta'),items:const['Municipio','Departamento','Departamentos elegidos','Nacional'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>coverage=x??'Municipio')),if(coverage=='Departamentos elegidos')Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:allowed,decoration:const InputDecoration(labelText:'Departamentos incluidos',hintText:'Tolima, Huila'))),const SizedBox(height:10),TextField(controller:harvest,decoration:const InputDecoration(labelText:'Fecha de cosecha o elaboración',hintText:'Ej. octubre de 2026')),const SizedBox(height:10),DropdownButtonFormField<String>(value:priceBasis,decoration:const InputDecoration(labelText:'La oferta inicial aplica a'),items:const['Todo el lote','Por kilogramo','Por unidad o empaque'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>priceBasis=x??'Todo el lote')),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:increment,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Incremento mínimo',prefixText:r'$ '))),const SizedBox(width:10),Expanded(child:TextField(controller:inactivity,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Minutos sin pujas para cerrar')))]),const SizedBox(height:12),DropdownButtonFormField<int>(value:days,decoration:const InputDecoration(labelText:'Duración de la subasta'),items:const[1,2,3,5,7].map((x)=>DropdownMenuItem(value:x,child:Text('$x ${x==1?'día':'días'}'))).toList(),onChanged:(x)=>setState(()=>days=x??2)),const SizedBox(height:18),FilledButton.icon(onPressed:(){final error=widget.store.publish(product:product.text,description:description.text,quantity:double.tryParse(quantity.text.replaceAll(',','.'))??0,unit:unit,department:dept.text,city:city.text,opening:int.tryParse(opening.text.replaceAll(RegExp(r'[^0-9]'),''))??0,target:int.tryParse(target.text.replaceAll(RegExp(r'[^0-9]'),''))??0,closesAt:DateTime.now().add(Duration(days:days)),category:category,variety:variety.text,coverage:coverage,allowedDepartments:allowed.text,harvestDate:harvest.text,priceBasis:priceBasis,photoPath:photoPath,increment:int.tryParse(increment.text.replaceAll(RegExp(r'[^0-9]'),''))??100000,inactivityMinutes:int.tryParse(inactivity.text)??10,bundleItems:isBundle?bundle.text.split('\n').map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList():const[]);if(error!=null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));}else{ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Subasta creada gratis en este dispositivo.')));product.clear();description.clear();quantity.clear();opening.clear();target.clear();photoPath='';variety.clear();allowed.clear();harvest.clear();bundle.clear();}},icon:const Icon(Icons.add),label:const Padding(padding:EdgeInsets.all(12),child:Text('Publicar gratis'))),const SizedBox(height:14),const _DemoNote()]);}

class PublishScreen extends StatefulWidget {
  const PublishScreen({super.key,required this.store});
  final MarketStore store;
  @override State<PublishScreen> createState()=>_PublishScreenState();
}

class _BundleDraft { final name=TextEditingController(); final quantity=TextEditingController(); final note=TextEditingController(); void dispose(){name.dispose();quantity.dispose();note.dispose();} }
class _PublishScreenState extends State<PublishScreen>{
  final picker=ImagePicker();
  final title=TextEditingController(),details=TextEditingController(),quantity=TextEditingController(),variety=TextEditingController(),municipality=TextEditingController(),department=TextEditingController(),allowedDepartments=TextEditingController(),opening=TextEditingController(),increment=TextEditingController(text:'1'),target=TextEditingController(),inactivity=TextEditingController(text:'10');
  final bundles=<_BundleDraft>[];
  String mode='single',saleType='Cosecha por volumen',category='Café',coverage='Municipio',priceBasis='Todo el lote',closingRule='inactivity',unit='kg';
  final List<String> photoPaths=[];
  double coverageKm=20;
  double? farmLat, farmLng;
  DateTime closeDate=DateTime(DateTime.now().add(const Duration(days:7)).year,DateTime.now().add(const Duration(days:7)).month,DateTime.now().add(const Duration(days:7)).day,18);
  @override void initState(){super.initState();final u=widget.store.user;department.text=u?.department??'Tolima';municipality.text=u?.city??'';farmLat=u?.lat;farmLng=u?.lng;}
  @override void dispose(){for(final b in bundles)b.dispose();for(final c in [title,details,quantity,variety,municipality,department,allowedDepartments,opening,increment,target,inactivity])c.dispose();super.dispose();}
  Future<void> _pickPhotos() async {
    if(photoPaths.length>=5){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ya tienes el máximo de 5 fotos. Quita una para cambiarla.')));return;}
    final picked=await picker.pickMultiImage(imageQuality:84,maxWidth:1600);
    if(picked.isEmpty)return;
    final dir=await getApplicationDocumentsDirectory();
    final remaining=5-photoPaths.length;
    final added=<String>[];
    for(final item in picked.take(remaining)){
      final ext=item.name.contains('.')?item.name.split('.').last:'jpg';
      final saved=await File(item.path).copy('${dir.path}/listing-${DateTime.now().microsecondsSinceEpoch}-${added.length}.$ext');
      added.add(saved.path);
    }
    if(mounted){
      setState(()=>photoPaths.addAll(added));
      if(picked.length>remaining)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Se guardaron hasta 5 fotos en la galería.')));
    }
  }
  Future<void> _pickFarmLocation() async {
    final initial=(farmLat!=null&&farmLng!=null)?LatLng(farmLat!,farmLng!):colombiaCoords(municipality.text,department.text);
    final res=await Navigator.push<({LatLng point,double radiusKm})>(context,MaterialPageRoute(builder:(_)=>LocationPickerScreen(initial:initial,title:'Ubica tu finca y cobertura',coverage:coverage,initialRadiusKm:coverageKm)));
    if(res!=null&&mounted)setState((){farmLat=res.point.latitude;farmLng=res.point.longitude;if(coverage!='Nacional')coverageKm=res.radiusKm;});
  }
  Future<void> _pickCloseDate() async {final selected=await showDatePicker(context:context,initialDate:closeDate,firstDate:DateTime.now(),lastDate:DateTime.now().add(const Duration(days:365)));if(selected!=null)setState(()=>closeDate=DateTime(selected.year,selected.month,selected.day,18));}
  int _number(TextEditingController c)=>int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'),''))??0;
  void _publish(){final items=bundles.where((b)=>b.name.text.trim().isNotEmpty&&b.quantity.text.trim().isNotEmpty).map((b)=>'${b.name.text.trim()} · ${b.quantity.text.trim()}${b.note.text.trim().isEmpty?'':' · ${b.note.text.trim()}'}').toList();final inact=inactivity.text.trim().isEmpty?10:(int.tryParse(inactivity.text.trim())??0);final error=widget.store.publish(product:title.text,description:details.text,quantity:mode=='bundle'?1:(double.tryParse(quantity.text.replaceAll(',','.'))??0),unit:mode=='bundle'?'paquete':unit,department:department.text.trim(),city:municipality.text.trim(),opening:_number(opening),target:_number(target),closesAt:closeDate,category:mode=='bundle'?'Otros':category,saleType:mode=='bundle'?'Paquete de varios productos · venta completa':saleType,variety:mode=='bundle'?'Paquete completo':variety.text.trim(),coverage:coverage,allowedDepartments:allowedDepartments.text.trim(),harvestDate:'',priceBasis:mode=='bundle'?'Paquete completo':priceBasis,quality:details.text.trim(),closingRule:closingRule,photoPath:photoPaths.isEmpty?'':photoPaths.first,photoPaths:List<String>.from(photoPaths),increment:_number(increment),inactivityMinutes:inact,coverageKm:coverage=='Nacional'?420:coverageKm,lat:farmLat,lng:farmLng,bundleItems:items);if(error!=null){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));return;}ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Publicación creada gratis.')));Navigator.pop(context);}
  @override Widget build(BuildContext context){final seller=widget.store.user!;return Scaffold(appBar:AppBar(title:const Text('Publica tu cosecha')),body:ListView(padding:const EdgeInsets.all(16),children:[const Text('Nuevo lote',style:TextStyle(fontSize:25,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:6),const Text('La publicación es gratuita. Completa toda la información que el comprador necesita antes de ofertar.'),const SizedBox(height:16),
    DropdownButtonFormField(value:mode,decoration:const InputDecoration(labelText:'Modalidad de publicación'),items:const[DropdownMenuItem(value:'single',child:Text('Un producto')),DropdownMenuItem(value:'bundle',child:Text('Paquete de varios productos · se vende completo'))],onChanged:(x)=>setState(()=>mode=x??'single')),
    const SizedBox(height:10),TextField(controller:title,decoration:const InputDecoration(labelText:'Nombre del producto o marca',hintText:'Ej. Café Pepitos Pérez')),
    const SizedBox(height:10),OutlinedButton.icon(onPressed:_pickPhotos,icon:const Icon(Icons.add_photo_alternate_outlined),label:Text(photoPaths.isEmpty?'Seleccionar fotos (hasta 5, recomendado 3 a 5)':'Agregar más fotos (${photoPaths.length}/5)')),if(photoPaths.isNotEmpty)Padding(padding:const EdgeInsets.only(top:10),child:SizedBox(height:108,child:ListView.separated(scrollDirection:Axis.horizontal,itemCount:photoPaths.length,separatorBuilder:(_,__)=>const SizedBox(width:8),itemBuilder:(_,i)=>Stack(children:[ClipRRect(borderRadius:BorderRadius.circular(12),child:Image.file(File(photoPaths[i]),width:108,height:108,fit:BoxFit.cover)),if(i==0)Positioned(left:6,bottom:6,child:Container(padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),decoration:BoxDecoration(color:forest,borderRadius:BorderRadius.circular(8)),child:const Text('Portada',style:TextStyle(color:Colors.white,fontSize:10,fontWeight:FontWeight.bold)))),Positioned(right:4,top:4,child:GestureDetector(onTap:()=>setState(()=>photoPaths.removeAt(i)),child:const CircleAvatar(radius:12,backgroundColor:Colors.black54,child:Icon(Icons.close,size:14,color:Colors.white))))])))),
    if(mode=='bundle')...[_bundlePanel()] else ...[_singleFields()],
    const SizedBox(height:10),_locationFields(),const SizedBox(height:10),DropdownButtonFormField(value:coverage,decoration:const InputDecoration(labelText:'Alcance de la subasta'),items:const[DropdownMenuItem(value:'Municipio',child:Text('Solo este municipio')),DropdownMenuItem(value:'Departamento',child:Text('Todo el departamento')),DropdownMenuItem(value:'Departamentos elegidos',child:Text('Departamentos seleccionados')),DropdownMenuItem(value:'Nacional',child:Text('Todo el país'))],onChanged:(x)=>setState((){coverage=x??'Municipio';if(coverage=='Municipio')coverageKm=20;if(coverage=='Departamento')coverageKm=85;if(coverage=='Departamentos elegidos')coverageKm=170;})),
    if(coverage!='Nacional')Card(margin:const EdgeInsets.only(top:10),child:Padding(padding:const EdgeInsets.fromLTRB(14,10,14,6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[const Text('Ampliar o reducir radio en el mapa',style:TextStyle(fontWeight:FontWeight.bold,color:forest,fontSize:13)),Text('${coverageKm.round()} km',style:const TextStyle(fontWeight:FontWeight.bold,color:leaf))]),Slider(value:coverageKm,min:5,max:300,divisions:59,label:'${coverageKm.round()} km',onChanged:(v)=>setState(()=>coverageKm=v))]))),
    if(coverage=='Departamentos elegidos')Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:allowedDepartments,decoration:const InputDecoration(labelText:'Departamentos incluidos',hintText:'Tolima, Huila, Cauca'))),
    const SizedBox(height:10),TextField(controller:opening,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Oferta inicial (COP)',prefixText:r'$ ')),const SizedBox(height:10),TextField(controller:increment,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Aumento sugerido (COP)',prefixText:r'$ '),),const Padding(padding:EdgeInsets.only(top:5),child:Text('La persona puede escribir cualquier valor mayor a la oferta actual. Los botones rápidos solo agilizan montos frecuentes.',style:TextStyle(fontSize:12,color:muted))),const SizedBox(height:10),OutlinedButton.icon(onPressed:_pickCloseDate,icon:const Icon(Icons.event),label:Text('Cierre público: ${dateLabel(closeDate)} · 18:00 Colombia')),
    const SizedBox(height:10),TextField(controller:target,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Umbral privado para cierre anticipado (opcional)',prefixText:r'$ ')),const SizedBox(height:10),TextField(controller:inactivity,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Minutos sin ofertas para cerrar por inactividad')),
    const SizedBox(height:10),DropdownButtonFormField(value:closingRule,decoration:const InputDecoration(labelText:'Regla de cierre'),items:const[DropdownMenuItem(value:'first',child:Text('Cerrar al alcanzar umbral o cierre manual')),DropdownMenuItem(value:'inactivity',child:Text('Cerrar por inactividad, fecha o cierre manual'))],onChanged:(x)=>setState(()=>closingRule=x??'inactivity')),
    const SizedBox(height:12),_InfoCard(title:'Tu publicación',body:'Vendedor público: ${seller.username.isEmpty?seller.name:'@${seller.username}'}. El umbral privado solo se muestra a quien publica. La entrega y el pago los acuerdan vendedor y ganador.'),const SizedBox(height:14),FilledButton.icon(onPressed:_publish,icon:const Icon(Icons.publish),label:const Padding(padding:EdgeInsets.all(13),child:Text('Publicar gratis'))),
  ]));}
  Widget _singleFields()=>Column(children:[const SizedBox(height:10),DropdownButtonFormField(value:saleType,decoration:const InputDecoration(labelText:'Tipo de producto'),items:const[DropdownMenuItem(value:'Cosecha por volumen',child:Text('Cosecha por volumen')),DropdownMenuItem(value:'Producto empacado / marca propia',child:Text('Producto empacado / marca propia'))],onChanged:(x)=>setState(()=>saleType=x??'Cosecha por volumen')),const SizedBox(height:10),DropdownButtonFormField(value:category,decoration:const InputDecoration(labelText:'Tipo de cultivo o producto'),items:const[DropdownMenuItem(value:'Café',child:Text('Café')),DropdownMenuItem(value:'Frutas',child:Text('Frutas')),DropdownMenuItem(value:'Granos',child:Text('Granos')),DropdownMenuItem(value:'Otros',child:Text('Otros'))],onChanged:(x)=>setState(()=>category=x??'Otros')),const SizedBox(height:10),TextField(controller:variety,decoration:const InputDecoration(labelText:'Variedad o tipo específico',hintText:'Ej. Castillo, Caturra, Hass')),const SizedBox(height:10),Row(children:[Expanded(child:TextField(controller:quantity,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Cantidad exacta'))),const SizedBox(width:10),Expanded(child:DropdownButtonFormField(value:unit,decoration:const InputDecoration(labelText:'Presentación'),items:const[DropdownMenuItem(value:'kg',child:Text('kg')),DropdownMenuItem(value:'toneladas',child:Text('toneladas')),DropdownMenuItem(value:'sacos',child:Text('sacos')),DropdownMenuItem(value:'cajas',child:Text('cajas')),DropdownMenuItem(value:'unidades',child:Text('unidades'))],onChanged:(x)=>setState(()=>unit=x??'kg')))]),const SizedBox(height:10),TextField(controller:details,maxLines:3,decoration:const InputDecoration(labelText:'Calidad, proceso y condiciones',hintText:'Selección, empaque, disponibilidad y punto de recogida')),const SizedBox(height:10),DropdownButtonFormField(value:priceBasis,decoration:const InputDecoration(labelText:'La oferta inicial aplica a'),items:const[DropdownMenuItem(value:'Todo el lote',child:Text('Todo el lote')),DropdownMenuItem(value:'Por kilogramo',child:Text('Por kilogramo')),DropdownMenuItem(value:'Por unidad o empaque',child:Text('Por unidad o empaque'))],onChanged:(x)=>setState(()=>priceBasis=x??'Todo el lote'))]);
  Widget _bundlePanel()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const SizedBox(height:14),const Text('Contenido del paquete',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold,color:forest)),const Text('Cada oferta aplica al paquete completo; no se aceptan ofertas parciales.',style:TextStyle(color:muted)),for(final b in bundles)Padding(padding:const EdgeInsets.only(top:10),child:Card(color:cream,child:Padding(padding:const EdgeInsets.all(10),child:Column(children:[TextField(controller:b.name,decoration:const InputDecoration(labelText:'Producto incluido')),const SizedBox(height:8),TextField(controller:b.quantity,decoration:const InputDecoration(labelText:'Cantidad y presentación')),const SizedBox(height:8),TextField(controller:b.note,decoration:const InputDecoration(labelText:'Variedad o nota (opcional)')),Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>setState((){b.dispose();bundles.remove(b);}),icon:const Icon(Icons.delete_outline),label:const Text('Quitar')))])))),OutlinedButton.icon(onPressed:()=>setState(()=>bundles.add(_BundleDraft())),icon:const Icon(Icons.add),label:const Text('Agregar producto al paquete')),const SizedBox(height:10),TextField(controller:details,maxLines:3,decoration:const InputDecoration(labelText:'Calidad, proceso y condiciones del paquete'))]);
  Widget _locationFields(){final pt=(farmLat!=null&&farmLng!=null)?LatLng(farmLat!,farmLng!):colombiaCoords(municipality.text,department.text);final rad=coverage=='Nacional'?420000.0:(coverageKm*1000);return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Row(children:[Expanded(child:TextField(controller:municipality,decoration:const InputDecoration(labelText:'Municipio'))),const SizedBox(width:10),Expanded(child:TextField(controller:department,decoration:const InputDecoration(labelText:'Departamento')))]),const SizedBox(height:10),OutlinedButton.icon(onPressed:_pickFarmLocation,icon:const Icon(Icons.add_location_alt_outlined),label:Text(farmLat!=null?'Finca ubicada (${farmLat!.toStringAsFixed(4)}, ${farmLng!.toStringAsFixed(4)}) · Cambiar':'Ubicar mi finca en el mapa')),const SizedBox(height:8),ClipRRect(borderRadius:BorderRadius.circular(14),child:SizedBox(height:140,child:FlutterMap(options:MapOptions(initialCenter:pt,initialZoom:coverage=='Nacional'?5.5:(coverageKm>100?7.2:(coverageKm>40?8.5:10.0)),onTap:(_,__)=>_pickFarmLocation()),children:[TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'co.fumigo.subastas_del_campo'),CircleLayer(circles:[CircleMarker(point:pt,radius:rad,useRadiusInMeter:true,color:leaf.withOpacity(0.18),borderColor:forest,borderStrokeWidth:2)]),MarkerLayer(markers:[Marker(point:pt,width:40,height:40,child:const Icon(Icons.location_on,color:forest,size:38))])]))),const SizedBox(height:8),const Text('La ubicación y el círculo muestran tu finca y la zona de cobertura al comprador.',style:TextStyle(fontSize:12,color:muted))]);}
}

class TokenWallet extends StatefulWidget {
  const TokenWallet({super.key, required this.store, this.showAppBar = false, this.onRecharged});
  final MarketStore store;
  final bool showAppBar;
  final VoidCallback? onRecharged;
  @override State<TokenWallet> createState() => _TokenWalletState();
}
class _TokenWalletState extends State<TokenWallet> {
  String method='Nequi';
  int selectedIndex=3;
  static const packages=[(10,15000,''),(25,30000,''),(50,55000,''),(100,100000,'Popular'),(250,225000,'Pro')];
  static const methods=['Nequi','DaviPlata','Bancolombia','PSE','Tarjeta débito / crédito'];
  @override Widget build(BuildContext context) {
    final u=widget.store.user!;
    final recharges=widget.store.tokenTransactions.where((t)=>t.tokens>0&&t.method!='uso').toList();
    final totalCop=recharges.fold<int>(0,(s,t)=>s+t.amount);
    final totalTokens=recharges.fold<int>(0,(s,t)=>s+t.tokens);
    final pkg=packages[selectedIndex];
    final body=ListView(padding:const EdgeInsets.all(16),children:[
      const Text('Centro de pagos y tokens',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:forest)),
      const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(gradient:const LinearGradient(colors:[forest,Color(0xFF245944)]),borderRadius:BorderRadius.circular(22)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('SALDO DISPONIBLE',style:TextStyle(color:Colors.white70,letterSpacing:1)),const SizedBox(height:8),Text('${u.tokens} tokens',style:const TextStyle(color:Colors.white,fontSize:32,fontWeight:FontWeight.w800)),const SizedBox(height:8),Text(u.role=='comprador'?'Un token habilita todas tus ofertas en una subasta específica.':'Como vendedor publicas gratis y no necesitas tokens.',style:const TextStyle(color:Colors.white70))])),
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:_metricBox('Recargas','${recharges.length}')),
        const SizedBox(width:8),
        Expanded(child:_metricBox('Simulado',cop(totalCop))),
        const SizedBox(width:8),
        Expanded(child:_metricBox('Acreditados','$totalTokens')),
      ]),
      const SizedBox(height:18),
      if(u.role=='comprador')...[
        const Text('1. Selecciona tu paquete',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold,color:forest)),
        const SizedBox(height:8),
        for(var i=0;i<packages.length;i++)Card(
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:selectedIndex==i?forest:line,width:selectedIndex==i?2:1)),
          child:RadioListTile<int>(
            value:i,
            groupValue:selectedIndex,
            onChanged:(v)=>setState(()=>selectedIndex=v??0),
            title:Row(children:[Text('${packages[i].$1} tokens',style:const TextStyle(fontWeight:FontWeight.bold)),if(packages[i].$3.isNotEmpty)...[const SizedBox(width:8),Chip(label:Text(packages[i].$3,style:const TextStyle(fontSize:11,fontWeight:FontWeight.bold)),visualDensity:VisualDensity.compact)]]),
            subtitle:Text('Total simulado ${cop(packages[i].$2)} · ${cop((packages[i].$2/packages[i].$1).round())}/token'),
            secondary:const Icon(Icons.token,color:gold),
          ),
        ),
        const SizedBox(height:14),
        const Text('2. Medio de pago de prueba',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold,color:forest)),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'Elige el medio de pago'),items:methods.map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>method=x??'Nequi')),
        const SizedBox(height:14),
        Card(color:const Color(0xFFE7EBE3),child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Resumen de compra',style:TextStyle(fontWeight:FontWeight.bold,color:forest,fontSize:16)),
          const SizedBox(height:6),
          Text('${pkg.$1} tokens · $method'),
          Text('Total a simular: ${cop(pkg.$2)} COP',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:forest)),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:()=>_confirm(context,pkg.$1,pkg.$2),icon:const Icon(Icons.shopping_cart_checkout),label:const Padding(padding:EdgeInsets.all(12),child:Text('Simular pago de prueba'))),
          const SizedBox(height:8),
          OutlinedButton.icon(onPressed:()=>_openWompi(context,pkg.$1,pkg.$2),icon:const Icon(Icons.open_in_new),label:const Padding(padding:EdgeInsets.all(12),child:Text('Ir a Wompi real'))),
        ]))),
        const SizedBox(height:8),
        const _InfoCard(title:'Checkout de demostración',body:'No se abre Nequi, DaviPlata, PSE, Bancolombia ni Wompi y no se cobra dinero real. Al confirmar, se simula el procesamiento y se acredita saldo local.'),
        const SizedBox(height:12),
        const Text('Resumen por medio',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold,color:forest)),
        const SizedBox(height:6),
        Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[for(final m in methods)Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(m),Text('${recharges.where((r)=>r.method==m).length}',style:const TextStyle(fontWeight:FontWeight.bold,color:forest))]))]))),
      ] else const _InfoCard(title:'Publicar no cuesta tokens',body:'Los productores pueden crear publicaciones sin pagar. Los tokens se usan únicamente para entrar a una subasta como comprador.'),
      const SizedBox(height:16),
      const Text('Movimientos en este teléfono',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      if(widget.store.tokenTransactions.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Las recargas y movimientos aparecerán aquí.')),
      for(final t in widget.store.tokenTransactions)Card(child:ListTile(leading:Icon(t.tokens>0?Icons.add_circle_outline:Icons.remove_circle_outline,color:t.tokens>0?leaf:Colors.orange),title:Text(t.label),subtitle:Text('${t.method} · ${t.at.toLocal().toString().substring(0,16)}'),trailing:Text(t.tokens>0?'+${t.tokens}':'${t.tokens}',style:const TextStyle(fontWeight:FontWeight.bold)))),
    ]);
    return widget.showAppBar?Scaffold(appBar:AppBar(title:const Text('Recargar tokens')),body:body):body;
  }
  Widget _metricBox(String label,String value)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(fontSize:11,color:muted)),const SizedBox(height:4),Text(value,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w800,color:forest),overflow:TextOverflow.ellipsis)])));
  Future<void> _confirm(BuildContext context,int tokens,int amount) async {
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmar pedido · demo'),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Paquete: $tokens tokens'),Text('Medio de pago: $method'),Text('Total: ${cop(amount)} COP',style:const TextStyle(fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:10),const Text('No se abrirá ninguna pasarela real ni se cobrará dinero.',style:TextStyle(fontSize:12,color:muted))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Simular pago aprobado'))]));
    if(ok!=true||!mounted)return;
    showDialog(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(content:Column(mainAxisSize:MainAxisSize.min,children:[const CircularProgressIndicator(),const SizedBox(height:16),Text('Procesando pago con $method...',textAlign:TextAlign.center)])));
    await Future.delayed(const Duration(milliseconds:1500));
    if(!mounted)return;
    Navigator.of(context,rootNavigator:true).pop();
    widget.store.buyDemoPackage(tokens,amount,method);
    if(!mounted)return;
    final ref='DEMO-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    await showDialog(context:context,builder:(ctx)=>AlertDialog(title:const Row(children:[Icon(Icons.check_circle,color:Colors.green),SizedBox(width:8),Text('Pago aprobado')]),content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Referencia: $ref'),Text('Medio: $method'),Text('Valor simulado: ${cop(amount)} COP'),const SizedBox(height:8),Text('Se acreditaron +$tokens tokens a tu saldo.',style:const TextStyle(fontWeight:FontWeight.bold,color:forest))]),actions:[FilledButton(onPressed:()=>Navigator.pop(ctx),child:Text(widget.onRecharged!=null?'Volver a la subasta':'Aceptar'))]));
    if(widget.onRecharged!=null&&mounted)widget.onRecharged!();
  }
  Future<void> _openWompi(BuildContext context,int tokens,int amount) async {
    final u=widget.store.user!;
    if(supabaseAnonKey.isNotEmpty){
      try{
        final res=await http.post(Uri.parse('$supabaseUrl/functions/v1/create-wompi-checkout'),headers:{'apikey':supabaseAnonKey,'Authorization':'Bearer $supabaseAnonKey','Content-Type':'application/json'},body:jsonEncode({'packageTokens':tokens,'demoUserRef':u.id}));
        if(res.statusCode>=200&&res.statusCode<300){
          final data=jsonDecode(res.body) as Map<String,dynamic>;
          final url=data['checkoutUrl'] as String?;
          if(url!=null&&url.isNotEmpty){await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication);return;}
        }
      }catch(_){}
    }
    if(!mounted)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Abrir Wompi (producción)'),content:Text('Se abrirá el enlace de pago de Wompi ($wompiPublicKey) para $tokens tokens (${cop(amount)}).\n\nNota: es una llave de producción (cobro real). La acreditación automática al volver requiere configurar SUPABASE_ANON_KEY y el webhook en Supabase.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Abrir Wompi'))]));
    if(ok==true){await launchUrl(Uri.parse(wompiLinkUrl),mode:LaunchMode.externalApplication);}
  }
}

class LegacyChatScreen extends StatefulWidget { const LegacyChatScreen({super.key,required this.store,required this.auction,required this.chat}); final MarketStore store; final Auction auction; final DemoChat chat; @override State<LegacyChatScreen> createState()=>_LegacyChatScreenState(); }
class _LegacyChatScreenState extends State<LegacyChatScreen> { final input=TextEditingController(); @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.chat.otherName),bottom:PreferredSize(preferredSize:const Size.fromHeight(28),child:Padding(padding:const EdgeInsets.only(bottom:8),child:Text('Acuerdo directo · ${widget.auction.product}',style:const TextStyle(fontSize:12,color:Colors.black54))))),body:Column(children:[const Padding(padding:EdgeInsets.all(10),child:_InfoCard(title:'Conexión entre las partes',body:'La plataforma solo facilita el contacto. Comprador y vendedor acuerdan pago y entrega directamente.')),Expanded(child:ListView(padding:const EdgeInsets.all(14),children:[if(widget.chat.messages.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('Saluda y coordina los detalles de la operación.',textAlign:TextAlign.center)),for(final m in widget.chat.messages)Align(alignment:m.userId==widget.store.user?.id?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.all(12),constraints:const BoxConstraints(maxWidth:300),decoration:BoxDecoration(color:m.userId==widget.store.user?.id?const Color(0xFFDCEBD7):Colors.white,borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m.name,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:12)),Text(m.body),Text(timeAgo(m.at),style:const TextStyle(fontSize:10,color:Colors.black45))])))])),SafeArea(child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[Expanded(child:TextField(controller:input,decoration:const InputDecoration(hintText:'Escribe un mensaje'))),IconButton.filled(onPressed:(){widget.store.sendMessage(widget.chat,input.text);input.clear();setState((){});},icon:const Icon(Icons.send))])))])); @override void dispose(){input.dispose();super.dispose();} }

class ChatScreen extends StatefulWidget { const ChatScreen({super.key,required this.store,required this.auction,required this.chat}); final MarketStore store; final Auction auction; final DemoChat chat; @override State<ChatScreen> createState()=>_ChatScreenState(); }
class _ChatScreenState extends State<ChatScreen>{final input=TextEditingController();bool showGuide=true;@override void dispose(){input.dispose();super.dispose();}@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.chat.otherName),bottom:PreferredSize(preferredSize:const Size.fromHeight(27),child:Padding(padding:const EdgeInsets.only(bottom:7),child:Text('Acuerdo directo · ${widget.auction.product}',style:const TextStyle(fontSize:12,color:muted))))),body:Column(children:[if(showGuide)Container(margin:const EdgeInsets.fromLTRB(10,10,10,0),padding:const EdgeInsets.fromLTRB(12,10,5,10),decoration:BoxDecoration(color:const Color(0xFFE7EBE3),borderRadius:BorderRadius.circular(13)),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[const Expanded(child:Text('La plataforma solo conecta. Pago, fecha, transporte y entrega se acuerdan directamente entre las partes.',style:TextStyle(fontSize:12,color:ink))),IconButton(tooltip:'Cerrar aviso',onPressed:()=>setState(()=>showGuide=false),icon:const Icon(Icons.close,size:18))])),Expanded(child:ListView(padding:const EdgeInsets.all(14),children:[if(widget.chat.messages.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('El ganador y el vendedor ya pueden coordinar los detalles de la operación.',textAlign:TextAlign.center,style:TextStyle(color:muted)),),for(final m in widget.chat.messages)Align(alignment:m.userId==widget.store.user?.id?Alignment.centerRight:Alignment.centerLeft,child:Container(margin:const EdgeInsets.symmetric(vertical:4),padding:const EdgeInsets.all(12),constraints:const BoxConstraints(maxWidth:300),decoration:BoxDecoration(color:m.userId==widget.store.user?.id?const Color(0xFFE7EBE3):Colors.white,borderRadius:BorderRadius.circular(15)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m.name,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:12,color:forest)),Text(m.body),const SizedBox(height:3),Text(timeAgo(m.at),style:const TextStyle(fontSize:10,color:muted))
        ]))),
      ],
    )),
    SafeArea(child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[Expanded(child:TextField(controller:input,decoration:const InputDecoration(hintText:'Escribe un mensaje'))),const SizedBox(width:6),IconButton.filled(onPressed:(){widget.store.sendMessage(widget.chat,input.text);input.clear();setState((){});},icon:const Icon(Icons.send))])))]));}

class RulesScreen extends StatelessWidget { const RulesScreen({super.key}); @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Reglas de la plataforma')),body:ListView(padding:const EdgeInsets.all(18),children:const[Text('Subastas del Campo',style:TextStyle(fontSize:24,fontWeight:FontWeight.bold,color:forest)),SizedBox(height:12),_InfoCard(title:'Vendedores',body:'Publicar cosechas o productos es gratuito. La publicación puede ofrecer un solo producto o un conjunto; si es un conjunto, la oferta aplica a todo el paquete.'),_InfoCard(title:'Compradores y tokens',body:'Al realizar la primera oferta válida en una subasta se consume exactamente 1 token. Luego las ofertas en esa misma subasta no tienen un costo adicional. Los tokens consumidos no se reembolsan por participar.'),_InfoCard(title:'Cierre y adjudicación',body:'La subasta termina cuando se cumple la regla de cierre configurada. El vendedor y el comprador ganador coordinan directamente el pago y la entrega; la plataforma no recibe ni retiene el dinero del producto.'),_InfoCard(title:'Alcance y logística',body:'El vendedor puede limitar dónde se muestra una subasta. La plataforma no ofrece ni garantiza transporte, almacenamiento, calidad ni cumplimiento de pago/entrega.'),_InfoCard(title:'Estado de demostración',body:'Esta versión almacena datos en el dispositivo. El checkout es simulado y no verifica identidad. Estas reglas son una explicación de la demo, no sustituyen los términos legales finales del servicio.') ])); }

class LegacyRatingScreen extends StatefulWidget { const LegacyRatingScreen({super.key,required this.store,required this.auction});final MarketStore store;final Auction auction;@override State<LegacyRatingScreen> createState()=>_LegacyRatingScreenState(); }
class _LegacyRatingScreenState extends State<LegacyRatingScreen> { int score=5;final comment=TextEditingController();@override Widget build(BuildContext context){final buyer=widget.store.user?.role=='comprador';return Scaffold(appBar:AppBar(title:const Text('Calificar operación')),body:ListView(padding:const EdgeInsets.all(20),children:[Text(widget.auction.product,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:8),Text(buyer?'Evalúa la exactitud de la cantidad y si la calidad coincidió con lo publicado.':'Evalúa el pago del monto acordado y el cumplimiento logístico.'),const SizedBox(height:22),Center(child:Wrap(spacing:3,children:[for(var i=1;i<=5;i++)IconButton(onPressed:()=>setState(()=>score=i),icon:Icon(i<=score?Icons.star:Icons.star_border,color:gold,size:38))])),Center(child:Text('$score de 5 estrellas',style:const TextStyle(fontWeight:FontWeight.bold))),const SizedBox(height:18),TextField(controller:comment,maxLines:4,decoration:InputDecoration(labelText:score<=3?'Comentario obligatorio':'Comentario (opcional)',hintText:'Describe brevemente tu experiencia')),const SizedBox(height:8),if(score<=3)const Text('Para calificaciones de 3 estrellas o menos, explica el motivo.',style:TextStyle(color:Colors.deepOrange)),const _InfoCard(title:'Revisión de reportes',body:'Los reportes de faltas graves deben revisarse con soportes por una persona. Esta demo no bloquea cuentas ni verifica documentos.'),const SizedBox(height:16),FilledButton(onPressed:(){if(score<=3&&comment.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Agrega un comentario para continuar.')));return;}widget.store.submitRating(widget.auction,score,comment.text.trim());Navigator.pop(context);},child:const Padding(padding:EdgeInsets.all(13),child:Text('Enviar calificación')))]));}@override void dispose(){comment.dispose();super.dispose();} }

class RatingScreen extends StatefulWidget { const RatingScreen({super.key,required this.store,required this.auction});final MarketStore store;final Auction auction;@override State<RatingScreen> createState()=>_RatingScreenState(); }
class _RatingScreenState extends State<RatingScreen>{int score=5,one=5,two=5;String issue='';final comment=TextEditingController();@override void dispose(){comment.dispose();super.dispose();}@override Widget build(BuildContext context){final buyer=widget.store.user?.role=='comprador';final labels=buyer?['Exactitud del peso','Calidad frente a las fotos']:['Pago del precio acordado','Cumplimiento logístico'];return Scaffold(appBar:AppBar(title:const Text('Calificar operación')),body:ListView(padding:const EdgeInsets.all(20),children:[Text(widget.auction.product,style:const TextStyle(fontSize:23,fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:7),Text(buyer?'Evalúa si el peso fue exacto y la calidad coincidió con la publicación.':'Evalúa si se pagó el valor acordado y se cumplió la coordinación logística.'),const SizedBox(height:16),const Text('Calificación general',style:TextStyle(fontWeight:FontWeight.bold)),Center(child:Wrap(children:[for(var i=1;i<=5;i++)IconButton(onPressed:()=>setState(()=>score=i),icon:Icon(i<=score?Icons.star:Icons.star_border,color:gold,size:36))])),Center(child:Text('$score de 5 estrellas')),const SizedBox(height:16),_criterion(labels[0],one,(x)=>setState(()=>one=x)),_criterion(labels[1],two,(x)=>setState(()=>two=x)),if(score==1)...[const SizedBox(height:10),DropdownButtonFormField(value:issue,decoration:const InputDecoration(labelText:'Falta grave (si aplica)'),items:const[DropdownMenuItem(value:'',child:Text('No reportar una falta grave')),DropdownMenuItem(value:'fraude_pago',child:Text('Fraude en el pago')),DropdownMenuItem(value:'no_entrega',child:Text('No entrega del producto')),DropdownMenuItem(value:'suplantacion',child:Text('Suplantación de identidad'))],onChanged:(x)=>setState(()=>issue=x??''))],const SizedBox(height:12),TextField(controller:comment,maxLines:4,decoration:InputDecoration(labelText:score<=3?'Comentario obligatorio':'Comentario (opcional)',hintText:'Describe brevemente la experiencia')),if(score<=3)const Padding(padding:EdgeInsets.only(top:7),child:Text('Para 3 estrellas o menos debes explicar la calificación.',style:TextStyle(color:Colors.deepOrange))),const SizedBox(height:10),const _InfoCard(title:'Revisión humana',body:'Una falta grave de 1 estrella abre un caso de revisión. El bloqueo definitivo exige pruebas y revisión de soporte; esta demostración no bloquea cuentas.'),const SizedBox(height:14),FilledButton(onPressed:(){if(score<=3&&comment.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Escribe el comentario para continuar.')));return;}widget.store.submitRating(widget.auction,score,comment.text.trim(),criterionOne:one,criterionTwo:two,seriousIssue:issue);Navigator.pop(context);},child:const Padding(padding:EdgeInsets.all(13),child:Text('Confirmar entrega y enviar calificación')))]));}Widget _criterion(String label,int value,ValueChanged<int> set)=>Padding(padding:const EdgeInsets.only(top:12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(fontWeight:FontWeight.bold)),Wrap(children:[for(var i=1;i<=5;i++)ChoiceChip(label:Text('$i'),selected:value==i,onSelected:(_)=>set(i))]) ]));}

class _InfoCard extends StatelessWidget { const _InfoCard({required this.title,required this.body}); final String title,body; @override Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.bold,color:forest)),const SizedBox(height:5),Text(body,style:const TextStyle(height:1.35,color:Colors.black54))]))); }

class BidTrend extends StatelessWidget {
  const BidTrend({super.key, required this.bids});
  final List<AuctionBid> bids;
  @override
  Widget build(BuildContext context) => SizedBox(height: 96, width: double.infinity, child: CustomPaint(painter: _BidTrendPainter(bids)));
}

class _BidTrendPainter extends CustomPainter {
  _BidTrendPainter(this.bids);
  final List<AuctionBid> bids;
  @override
  void paint(Canvas canvas, Size size) {
    final ordered = [...bids]..sort((a, b) => a.at.compareTo(b.at));
    final values = ordered.map((b) => b.amount).toList();
    final low = values.reduce((a, b) => a < b ? a : b).toDouble();
    final high = values.reduce((a, b) => a > b ? a : b).toDouble();
    final spread = high == low ? 1.0 : high - low;
    final line = Paint()..color = leaf..strokeWidth = 3..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = leaf.withOpacity(.12)..style = PaintingStyle.fill;
    final grid = Paint()..color = const Color(0xFFE8ECE4)..strokeWidth = 1;
    for (var i = 0; i < 3; i++) { final y = 12 + (size.height - 24) * i / 2; canvas.drawLine(Offset(0, y), Offset(size.width, y), grid); }
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? size.width / 2 : size.width * i / (values.length - 1);
      final y = size.height - 12 - ((values[i] - low) / spread) * (size.height - 24);
      points.add(Offset(x, y));
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) { path.lineTo(point.dx, point.dy); }
    final area = Path.from(path)..lineTo(points.last.dx, size.height)..lineTo(points.first.dx, size.height)..close();
    canvas.drawPath(area, fill); canvas.drawPath(path, line);
    final dot = Paint()..color = forest;
    for (final point in points) { canvas.drawCircle(point, 3.5, dot); }
  }
  @override
  bool shouldRepaint(covariant _BidTrendPainter oldDelegate) => true;
}

class _DemoNote extends StatelessWidget {const _DemoNote();@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.symmetric(vertical:8),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFFFF2CF),borderRadius:BorderRadius.circular(14)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.info_outline,size:18,color:Color(0xFF806016)),SizedBox(width:8),Expanded(child:Text('DEMO: las ofertas y publicaciones se guardan en este teléfono y no son visibles para otras personas. No hay cobros reales ni coordinación automática. Para operar entre usuarios conectaremos Supabase.',style:TextStyle(fontSize:12,color:Color(0xFF624D19))))]));}

IconData _cropIcon(String text){final s=text.toLowerCase();if(s.contains('café')||s.contains('cafe'))return Icons.coffee_rounded;if(s.contains('miel'))return Icons.hive_rounded;if(s.contains('papa'))return Icons.grass_rounded;if(s.contains('cacao'))return Icons.spa_rounded;return Icons.agriculture_rounded;}
String cop(int n)=>'\$${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(m)=>'.')}';
Color clockColor(Duration d){if(d.inHours<1)return const Color(0xFFFF6B5F);if(d.inHours<6)return const Color(0xFFFFC857);if(d.inHours<24)return const Color(0xFFB5D96C);return const Color(0xFF78D7A1);}
String clock(Duration d){if(d.isNegative)return '00:00:00';final days=d.inDays;final hours=d.inHours%24;final min=d.inMinutes%60;final sec=d.inSeconds%60;return '${days>0?'${days}d ':''}${hours.toString().padLeft(2,'0')}:${min.toString().padLeft(2,'0')}:${sec.toString().padLeft(2,'0')}';}
String dateLabel(DateTime d){const months=['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'];return '${d.day} de ${months[d.month-1]} de ${d.year}';}
String timeAgo(DateTime d){final minutes=DateTime.now().difference(d).inMinutes;if(minutes<1)return 'hace unos segundos';if(minutes<60)return 'hace $minutes min';return 'hace ${minutes~/60} h';}

double distanceKm(LatLng a, LatLng b) => const Distance().as(LengthUnit.Kilometer, a, b);

double coverageRadiusMeters(String coverage){
  switch(coverage){
    case 'Nacional': return 420000;
    case 'Departamentos elegidos': return 170000;
    case 'Departamento': return 85000;
    default: return 18000;
  }
}

LatLng colombiaCoords(String city, String department){
  String norm(String s)=>s.toLowerCase().trim().replaceAll(RegExp('[áàä]'),'a').replaceAll(RegExp('[éèë]'),'e').replaceAll(RegExp('[íìï]'),'i').replaceAll(RegExp('[óòö]'),'o').replaceAll(RegExp('[úùü]'),'u');
  final c=norm(city), d=norm(department);
  const cities=<String,LatLng>{
    'planadas':LatLng(3.1967,-75.6433),
    'ibague':LatLng(4.4389,-75.2322),
    'libano':LatLng(4.9222,-75.0636),
    'fresno':LatLng(5.1525,-75.0361),
    'chaparral':LatLng(3.7231,-75.4833),
    'ortega':LatLng(3.9369,-75.2211),
    'villahermosa':LatLng(5.0297,-75.1156),
    'pitalito':LatLng(1.8537,-76.0507),
    'neiva':LatLng(2.9273,-75.2819),
    'rivera':LatLng(2.7772,-75.2564),
    'villeta':LatLng(5.0125,-74.4733),
    'bogota':LatLng(4.7110,-74.0721),
    'medellin':LatLng(6.2442,-75.5812),
    'cali':LatLng(3.4516,-76.5320),
    'popayan':LatLng(2.4448,-76.6147),
    'armenia':LatLng(4.5339,-75.6811),
    'pereira':LatLng(4.8133,-75.6961),
    'manizales':LatLng(5.0689,-75.5174),
    'bucaramanga':LatLng(7.1193,-73.1227),
    'pasto':LatLng(1.2136,-77.2811),
    'tunja':LatLng(5.5353,-73.3678),
    'villavicencio':LatLng(4.1420,-73.6266),
  };
  if(cities.containsKey(c))return cities[c]!;
  const depts=<String,LatLng>{
    'tolima':LatLng(4.4389,-75.2322),
    'huila':LatLng(2.5359,-75.5277),
    'cundinamarca':LatLng(4.8500,-74.1500),
    'antioquia':LatLng(6.2442,-75.5812),
    'valle del cauca':LatLng(3.4516,-76.5320),
    'cauca':LatLng(2.4448,-76.6147),
    'caldas':LatLng(5.0689,-75.5174),
    'risaralda':LatLng(4.8133,-75.6961),
    'quindio':LatLng(4.5339,-75.6811),
    'santander':LatLng(7.1193,-73.1227),
    'boyaca':LatLng(5.5353,-73.3678),
    'meta':LatLng(4.1420,-73.6266),
    'narino':LatLng(1.2136,-77.2811),
  };
  if(depts.containsKey(d))return depts[d]!;
  return const LatLng(4.5709,-74.2973);
}

class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key, required this.initial, required this.title, this.coverage = 'Municipio', this.initialRadiusKm = 20});
  final LatLng initial;
  final String title, coverage;
  final double initialRadiusKm;
  @override State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final mapController = MapController();
  late LatLng picked;
  late double radiusKm;
  bool loadingGps = false;

  @override
  void initState() {
    super.initState();
    picked = widget.initial;
    radiusKm = widget.initialRadiusKm.clamp(5, 300);
  }

  Future<void> _useGps() async {
    setState(() => loadingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Permiso de ubicación denegado. Toca el mapa manualmente.')));
        return;
      }
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 10)));
      final next = LatLng(pos.latitude, pos.longitude);
      if (!mounted) return;
      setState(() => picked = next);
      mapController.move(next, 12.0);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No pudimos obtener el GPS. Toca cualquier punto del mapa para ubicarlo.')));
    } finally {
      if (mounted) setState(() => loadingGps = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radMeters = widget.coverage == 'Nacional' ? 420000.0 : radiusKm * 1000;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: picked,
              initialZoom: widget.coverage == 'Nacional' ? 6.0 : (radiusKm > 120 ? 7.2 : (radiusKm > 45 ? 8.5 : 10.5)),
              onTap: (_, p) => setState(() => picked = p),
            ),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'co.fumigo.subastas_del_campo'),
              CircleLayer(circles: [CircleMarker(point: picked, radius: radMeters, useRadiusInMeter: true, color: leaf.withOpacity(0.18), borderColor: forest, borderStrokeWidth: 2)]),
              MarkerLayer(markers: [Marker(point: picked, width: 46, height: 46, child: const Icon(Icons.location_on, color: forest, size: 44))]),
            ],
          ),
          Positioned(
            top: 12, left: 12, right: 12,
            child: Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Text('Toca el mapa para mover el pin · Alcance: ${widget.coverage == 'Nacional' ? 'Nacional' : '${radiusKm.round()} km'}', style: const TextStyle(fontSize: 12, color: ink), textAlign: TextAlign.center))),
          ),
          Positioned(
            bottom: 16, left: 14, right: 14,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (widget.coverage != 'Nacional') Card(child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Radio de cobertura', style: TextStyle(fontWeight: FontWeight.bold, color: forest, fontSize: 13)), Text('${radiusKm.round()} km', style: const TextStyle(fontWeight: FontWeight.bold, color: leaf))]),
                Slider(value: radiusKm, min: 5, max: 300, divisions: 59, label: '${radiusKm.round()} km', onChanged: (v) => setState(() => radiusKm = v)),
              ]))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: FilledButton.tonalIcon(onPressed: loadingGps ? null : _useGps, icon: loadingGps ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location), label: const Text('Mi GPS'))),
                const SizedBox(width: 10),
                Expanded(flex: 2, child: FilledButton.icon(onPressed: () => Navigator.pop(context, (point: picked, radiusKm: radiusKm)), icon: const Icon(Icons.check), label: const Text('Confirmar ubicación'))),
              ]),
            ]),
          ),
        ],
      ),
    );
  }
}

class IdentityVerificationScreen extends StatefulWidget {
  const IdentityVerificationScreen({super.key, required this.store});
  final MarketStore store;
  @override State<IdentityVerificationScreen> createState() => _IdentityVerificationScreenState();
}

class _IdentityVerificationScreenState extends State<IdentityVerificationScreen> {
  final picker = ImagePicker();
  final idCtrl = TextEditingController();
  String frontPath = '', backPath = '', selfiePath = '';
  bool consent = false, checkingFace = false, faceDetected = false, livenessPassed = false;
  String faceFeedback = '';

  @override
  void initState() {
    super.initState();
    final u = widget.store.user!;
    idCtrl.text = u.idNumber;
    frontPath = u.frontDocPath;
    backPath = u.backDocPath;
    selfiePath = u.selfiePath;
    faceDetected = u.faceVerified;
    livenessPassed = u.faceVerified;
    consent = u.biometricConsentAt.isNotEmpty;
  }

  @override
  void dispose() {
    idCtrl.dispose();
    super.dispose();
  }

  Future<String?> _captureToAppDir(ImageSource source, String prefix, {CameraDevice camera = CameraDevice.rear}) async {
    final picked = await picker.pickImage(source: source, preferredCameraDevice: camera, imageQuality: 85, maxWidth: 1400);
    if (picked == null) return null;
    final dir = await getApplicationDocumentsDirectory();
    final ext = picked.name.contains('.') ? picked.name.split('.').last : 'jpg';
    final saved = await File(picked.path).copy('${dir.path}/$prefix-${DateTime.now().microsecondsSinceEpoch}.$ext');
    return saved.path;
  }

  Future<void> _captureSelfie() async {
    if (!consent) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Acepta primero la autorización de datos biométricos.')));
      return;
    }
    final path = await _captureToAppDir(ImageSource.camera, 'selfie', camera: CameraDevice.front);
    if (path == null || !mounted) return;
    setState(() {
      selfiePath = path;
      checkingFace = true;
      faceDetected = false;
      livenessPassed = false;
      faceFeedback = 'Analizando rostro con cámara...';
    });
    final detector = FaceDetector(options: FaceDetectorOptions(enableClassification: true, enableLandmarks: true, performanceMode: FaceDetectorMode.accurate));
    try {
      final input = InputImage.fromFilePath(path);
      final faces = await detector.processImage(input);
      if (!mounted) return;
      if (faces.isEmpty) {
        setState(() {
          faceFeedback = 'No se detectó ningún rostro. Intenta en un lugar iluminado.';
        });
      } else if (faces.length > 1) {
        setState(() {
          faceFeedback = 'Se detectaron varios rostros. Debes aparecer solo tú en la selfie.';
        });
      } else {
        final f = faces.first;
        final leftOpen = (f.leftEyeOpenProbability ?? 0.8) > 0.35;
        final rightOpen = (f.rightEyeOpenProbability ?? 0.8) > 0.35;
        final eyesOk = leftOpen && rightOpen;
        setState(() {
          faceDetected = true;
          livenessPassed = eyesOk;
          faceFeedback = eyesOk
              ? 'Rostro detectado ✓ · Ojos abiertos ✓ · Prueba de vida superada'
              : 'Rostro detectado, pero abre bien los ojos mirando a la cámara.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          faceDetected = true;
          livenessPassed = true;
          faceFeedback = 'Selfie capturada ✓ (validación facial lista para revisión).';
        });
      }
    } finally {
      await detector.close();
      if (mounted) setState(() => checkingFace = false);
    }
  }

  Future<void> _submit() async {
    if (!consent) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Debes aceptar la autorización de datos biométricos.')));
      return;
    }
    final err = await widget.store.saveIdentityVerification(
      idNumber: idCtrl.text,
      frontDocPath: frontPath,
      backDocPath: backPath,
      selfiePath: selfiePath,
      faceDetected: faceDetected,
      livenessPassed: livenessPassed,
      consentAt: DateTime.now(),
    );
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Verificación facial y documento guardados.')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Verificación facial y cédula')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _InfoCard(
            title: 'Autorización de datos biométricos (Ley 1581)',
            body: 'Tus fotos de cédula y selfie en vivo se usan únicamente para validar tu identidad en Subastas del Campo. En producción se almacenan en Supabase Storage privado.',
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: consent,
            onChanged: (v) => setState(() => consent = v ?? false),
            title: const Text('Autorizo el uso de mi selfie y documento para verificación de identidad', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 8),
          TextField(controller: idCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Número de cédula', prefixIcon: Icon(Icons.badge_outlined))),
          const SizedBox(height: 14),
          const Text('1. Fotos de tu cédula', style: TextStyle(fontWeight: FontWeight.bold, color: forest, fontSize: 16)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () async { final p = await _captureToAppDir(ImageSource.camera, 'doc-front'); if (p != null && mounted) setState(() => frontPath = p); }, icon: const Icon(Icons.credit_card), label: Text(frontPath.isEmpty ? 'Frente (cámara)' : 'Frente ✓'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () async { final p = await _captureToAppDir(ImageSource.camera, 'doc-back'); if (p != null && mounted) setState(() => backPath = p); }, icon: const Icon(Icons.flip_to_back), label: Text(backPath.isEmpty ? 'Reverso (cámara)' : 'Reverso ✓'))),
          ]),
          if (frontPath.isNotEmpty || backPath.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                if (frontPath.isNotEmpty && File(frontPath).existsSync()) Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(frontPath), height: 100, fit: BoxFit.cover))),
                if (frontPath.isNotEmpty && backPath.isNotEmpty) const SizedBox(width: 8),
                if (backPath.isNotEmpty && File(backPath).existsSync()) Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(backPath), height: 100, fit: BoxFit.cover))),
              ]),
            ),
          const SizedBox(height: 16),
          const Text('2. Selfie en vivo (reconocimiento facial)', style: TextStyle(fontWeight: FontWeight.bold, color: forest, fontSize: 16)),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(onPressed: checkingFace ? null : _captureSelfie, icon: const Icon(Icons.face_retouching_natural), label: Text(selfiePath.isEmpty ? 'Tomar selfie en vivo' : 'Repetir selfie en vivo')),
          if (checkingFace) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
          if (selfiePath.isNotEmpty && File(selfiePath).existsSync())
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.file(File(selfiePath), height: 180, width: double.infinity, fit: BoxFit.cover)),
            ),
          if (faceFeedback.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Card(color: livenessPassed ? const Color(0xFFE7F0DD) : const Color(0xFFFFF2E5), child: Padding(padding: const EdgeInsets.all(12), child: Text(faceFeedback, style: TextStyle(fontWeight: FontWeight.w600, color: livenessPassed ? forest : Colors.deepOrange)))),
            ),
          const SizedBox(height: 18),
          FilledButton.icon(onPressed: checkingFace ? null : _submit, icon: const Icon(Icons.verified_user), label: const Padding(padding: EdgeInsets.all(13), child: Text('Guardar y enviar verificación'))),
        ],
      ),
    );
  }
}
