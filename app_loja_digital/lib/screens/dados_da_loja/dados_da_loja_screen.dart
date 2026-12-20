import 'dart:async';

import 'package:app_loja_digital/common/address_form.dart';
import 'package:app_loja_digital/core/tenant.dart';
import 'package:app_loja_digital/helpers/br_format.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/models/vendedor.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// "Dados da loja" (L41): quem vende, para o rodapé do site. Só o dono.
class DadosDaLojaScreen extends StatelessWidget {
  const DadosDaLojaScreen({super.key});

  static Future<void> gravarNoFirestore(Map<String, dynamic> vendedor) => Tenant
      .storeRef
      .update({'vendedor': vendedor})
      .timeout(const Duration(seconds: 20));

  @override
  Widget build(BuildContext context) {
    final dono = context.watch<UserManager>().masterEnabled;
    final vendedor = context.watch<TenantManager>().store?.vendedor;
    return Scaffold(
      appBar: AppBar(title: const Text('Dados da loja')),
      body: CorpoDosDadosDaLoja(
        dono: dono,
        vendedor: vendedor,
        gravar: gravarNoFirestore,
      ),
    );
  }
}

/// O que a tela mostra: o formulário para o dono; para os outros, o aviso.
class CorpoDosDadosDaLoja extends StatelessWidget {
  const CorpoDosDadosDaLoja({
    super.key,
    required this.dono,
    this.vendedor,
    this.gravar = DadosDaLojaScreen.gravarNoFirestore,
  });

  final bool dono;
  final Vendedor? vendedor;
  final Future<void> Function(Map<String, dynamic> vendedor) gravar;

  @override
  Widget build(BuildContext context) {
    if (!dono) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Só o dono da loja preenche os dados da loja.'),
        ),
      );
    }
    return FormularioDoVendedor(
      key: ValueKey(vendedor == null),
      inicial: vendedor,
      gravar: gravar,
    );
  }
}

class FormularioDoVendedor extends StatefulWidget {
  const FormularioDoVendedor({super.key, this.inicial, required this.gravar});

  final Vendedor? inicial;
  final Future<void> Function(Map<String, dynamic> vendedor) gravar;

  static const aviso = 'Estes dados aparecem no site para quem compra.';

  @override
  State<FormularioDoVendedor> createState() => _FormularioDoVendedorState();
}

class _FormularioDoVendedorState extends State<FormularioDoVendedor> {
  final _form = GlobalKey<FormState>();
  final _documento = TextEditingController();
  final _nome = TextEditingController();
  final _contato = TextEditingController();
  late final AddressFormController _endereco;
  var _tipo = Vendedor.tipoCpf;
  var _gravando = false;

  bool get _cnpj => _tipo == Vendedor.tipoCnpj;

  @override
  void initState() {
    super.initState();
    final v = widget.inicial;
    _endereco = AddressFormController(v?.endereco);
    if (v != null) {
      _tipo = v.tipo;
      _documento.text = v.cnpj ? Br.cnpj(v.documento) : Br.cpf(v.documento);
      _nome.text = v.nome;
      _contato.text = v.contato;
    }
  }

  @override
  void dispose() {
    _documento.dispose();
    _nome.dispose();
    _contato.dispose();
    _endereco.dispose();
    super.dispose();
  }

  void _trocarTipo(String tipo) {
    if (tipo == _tipo) return;
    setState(() {
      _tipo = tipo;
      // Um número de CPF nunca é um CNPJ: começa de novo.
      _documento.clear();
    });
  }

  Future<void> _salvar() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final vendedor = Vendedor(
      tipo: _tipo,
      documento: _documento.text,
      nome: _nome.text,
      endereco: _endereco.build(),
      contato: _contato.text,
    );
    setState(() => _gravando = true);
    final aviso = ScaffoldMessenger.of(context);
    try {
      await widget.gravar(vendedor.toMap());
      aviso.showSnackBar(
        const SnackBar(content: Text('Dados da loja salvos.')),
      );
    } on TimeoutException {
      aviso.showSnackBar(
        const SnackBar(content: Text('Sem conexão. Tente de novo.')),
      );
    } catch (_) {
      aviso.showSnackBar(
        const SnackBar(
          content: Text('Não foi possível salvar. Tente de novo.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _gravando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    const dec = InputDecoration(isDense: true, border: OutlineInputBorder());
    return Form(
      key: _form,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: const ListTile(
                  leading: Icon(Icons.public),
                  title: Text(FormularioDoVendedor.aviso),
                ),
              ),
              gap,
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: Vendedor.tipoCpf, label: Text('CPF')),
                  ButtonSegment(value: Vendedor.tipoCnpj, label: Text('CNPJ')),
                ],
                selected: {_tipo},
                onSelectionChanged: (s) => _trocarTipo(s.first),
              ),
              gap,
              TextFormField(
                key: const ValueKey('campo_documento'),
                controller: _documento,
                keyboardType: _cnpj ? TextInputType.text : TextInputType.number,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  if (_cnpj) CnpjFormatter() else MaskFormatter.cpf,
                ],
                decoration: dec.copyWith(
                  labelText: _cnpj ? 'CNPJ' : 'CPF',
                  hintText: _cnpj ? '00.000.000/0000-00' : '000.000.000-00',
                ),
                validator: (v) => conferirDocumento(v, cnpj: _cnpj),
              ),
              gap,
              TextFormField(
                key: const ValueKey('campo_nome'),
                controller: _nome,
                textCapitalization: TextCapitalization.words,
                decoration: dec.copyWith(
                  labelText: _cnpj ? 'Razão social' : 'Nome completo',
                ),
                validator:
                    (v) =>
                        (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
              ),
              gap,
              const Text(
                'Endereço',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              AddressFormFields(_endereco),
              gap,
              TextFormField(
                key: const ValueKey('campo_contato'),
                controller: _contato,
                keyboardType: TextInputType.emailAddress,
                decoration: dec.copyWith(labelText: 'E-mail ou telefone'),
                validator: conferirContato,
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _gravando ? null : _salvar,
                child:
                    _gravando
                        ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Text('Salvar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
