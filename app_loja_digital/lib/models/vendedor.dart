import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/address.dart';

/// Quem vende (L41): `stores/{id}.vendedor`, público. A lei do comércio
/// eletrônico pede que o site mostre quem vende: CPF ou CNPJ, nome,
/// endereço e contato. Aparece no rodapé da página inicial.
class Vendedor {
  Vendedor({
    this.tipo = tipoCpf,
    this.documento = '',
    this.nome = '',
    Address? endereco,
    this.contato = '',
  }) : endereco = endereco ?? Address();

  factory Vendedor.fromMap(Map<String, dynamic> map) => Vendedor(
    tipo: map['tipo'] == tipoCnpj ? tipoCnpj : tipoCpf,
    documento: (map['documento'] ?? '') as String,
    nome: (map['nome'] ?? '') as String,
    endereco: Address.fromMap(
      Map<String, dynamic>.from(map['endereco'] as Map? ?? {}),
    ),
    contato: (map['contato'] ?? '') as String,
  );

  /// `null` quando a loja ainda não preencheu.
  static Vendedor? deDocumento(Object? valor) =>
      valor is Map ? Vendedor.fromMap(Map<String, dynamic>.from(valor)) : null;

  static const tipoCpf = 'cpf';
  static const tipoCnpj = 'cnpj';

  final String tipo;

  /// Só os dígitos (CPF) ou dígitos e letras maiúsculas (CNPJ).
  final String documento;
  final String nome;
  final Address endereco;

  /// E-mail ou telefone.
  final String contato;

  bool get cnpj => tipo == tipoCnpj;

  /// Documento conferido e nome preenchido: o rodapé aparece.
  bool get completo =>
      nome.trim().isNotEmpty &&
      (cnpj ? Br.isValidCnpj(documento) : Br.isValidCpf(documento));

  /// "CPF 123.456.789-09" ou "CNPJ 12.ABC.345/01DE-35".
  String get documentoFormatado =>
      cnpj ? 'CNPJ ${Br.cnpj(documento)}' : 'CPF ${Br.cpf(documento)}';

  /// Contato como aparece: telefone com máscara, e-mail como está.
  String get contatoFormatado {
    final c = contato.trim();
    if (c.contains('@')) return c;
    final d = Br.digits(c);
    if (d.length == 11) {
      return '(${d.substring(0, 2)}) ${d.substring(2, 7)}-${d.substring(7)}';
    }
    if (d.length == 10) {
      return '(${d.substring(0, 2)}) ${d.substring(2, 6)}-${d.substring(6)}';
    }
    return c;
  }

  /// Endereço numa linha, sem pedaços vazios.
  String get enderecoEmLinha {
    final e = endereco;
    if (e.street.trim().isEmpty && e.city.trim().isEmpty) return '';
    final rua = [
      e.street,
      e.number,
      e.complement,
    ].where((p) => p.trim().isNotEmpty).join(', ');
    final cidade = [
      e.city,
      e.state,
    ].where((p) => p.trim().isNotEmpty).join('/');
    return [
      rua,
      e.district,
      cidade,
      if (e.zipCode.isNotEmpty) 'CEP ${Br.cep(e.zipCode)}',
    ].where((p) => p.trim().isNotEmpty).join(' - ');
  }

  Map<String, dynamic> toMap() => {
    'tipo': tipo,
    'documento': cnpj ? Br.cnpjLimpo(documento) : Br.digits(documento),
    'nome': nome.trim(),
    'endereco': endereco.toMap(),
    'contato': contato.trim(),
  };
}

/// Conferência do contato: e-mail com cara de e-mail ou telefone com DDD.
String? conferirContato(String? valor) {
  final c = (valor ?? '').trim();
  if (c.isEmpty) return 'Informe um e-mail ou telefone';
  if (c.contains('@')) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(c)
        ? null
        : 'E-mail inválido';
  }
  final d = Br.digits(c);
  return d.length == 10 || d.length == 11
      ? null
      : 'Telefone com DDD (10 ou 11 números) ou e-mail';
}

/// Conferência do documento conforme o tipo.
String? conferirDocumento(String? valor, {required bool cnpj}) {
  final v = valor ?? '';
  if (v.trim().isEmpty) return cnpj ? 'Informe o CNPJ' : 'Informe o CPF';
  return cnpj
      ? (Br.isValidCnpj(v) ? null : 'CNPJ inválido')
      : (Br.isValidCpf(v) ? null : 'CPF inválido');
}
