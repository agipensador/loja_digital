import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Identidade da loja (tenant) que este build/execução atende.
///
/// - Dev/app nativo: `flutter run --dart-define=STORE_ID=loja_ju`
///   (configs prontas no .vscode/launch.json).
/// - Site único (L7): com `--dart-define=MULTI_LOJA=true` na web, a loja vem
///   do primeiro pedaço do endereço (`lojas.inforizz.com/<slug>`), fixada no
///   `main` antes de qualquer leitura ([abrirPeloEndereco]). Sem a flag, vale
///   o dart-define (sites e apps por loja).
///
/// TODA leitura/escrita de dados da loja passa por aqui — é o que garante o
/// isolamento multi-tenant e permite migrar de banco no futuro sem tocar
/// nas telas. Ver docs/ARQUITETURA_SAAS.md §2.5.
class Tenant {
  Tenant._();

  static const String _buildStoreId = String.fromEnvironment(
    'STORE_ID',
    defaultValue: 'loja_ju',
  );

  /// Site único: a loja sai do endereço, não do build (L7).
  static const bool multiLoja = bool.fromEnvironment('MULTI_LOJA');

  static String? _override;
  static String? _doEndereco;

  /// Loja deste build (flavor), ou a do endereço no site único. Só o painel
  /// admin troca em tempo de execução ([useStore]); os apps das lojas nunca
  /// trocam, e o site único só troca recarregando a página.
  static String get storeId => _override ?? _doEndereco ?? _buildStoreId;

  /// Site único: fixa a loja do endereço. Chamado uma vez, no `main`, antes
  /// de qualquer leitura.
  static void abrirPeloEndereco(String slug) => _doEndereco = slug;

  /// Painel da plataforma: passa a ler/escrever a loja [id].
  static void useStore(String? id) => _override = id;

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// Documento raiz da loja: stores/{storeId}.
  static DocumentReference<Map<String, dynamic>> get storeRef =>
      _db.collection('stores').doc(storeId);

  /// Subcoleção da loja: stores/{storeId}/{name}.
  static CollectionReference<Map<String, dynamic>> col(String name) =>
      storeRef.collection(name);

  /// Pasta da loja no Storage: stores/{storeId}/{folder}.
  static Reference storageFolder(String folder) => FirebaseStorage.instance
      .ref()
      .child('stores')
      .child(storeId)
      .child(folder);
}
