import 'package:app_loja_digital/models/staff_member.dart';
import 'package:app_loja_digital/common/custom_drawer/custom_drawer.dart';
import 'package:app_loja_digital/models/home_manager.dart';
import 'package:app_loja_digital/models/tenant_manager.dart';
import 'package:app_loja_digital/models/theme_manager.dart';
import 'package:app_loja_digital/models/user_manager.dart';
import 'package:app_loja_digital/screens/home/components/add_section_widget.dart';
import 'package:app_loja_digital/screens/home/components/rodape_da_loja.dart';
import 'package:app_loja_digital/screens/home/components/section_widget.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final background = context.watch<ThemeManager>().background;
    // Cor legível sobre o fundo escolhido pelo admin (título e ícones do topo).
    final onBg = ThemeManager.onColor(background);
    return Scaffold(
      drawer: const CustomDrawer(),
      backgroundColor: background,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            snap: true,
            floating: true,
            elevation: 0,
            backgroundColor: Colors.transparent,
            foregroundColor: onBg,
            centerTitle: true,
            title: Consumer2<HomeManager, ThemeManager>(
              builder: (_, homeManager, theme, __) {
                if (homeManager.editing) {
                  // Em edição, o admin pode alterar o título aqui mesmo.
                  return TextFormField(
                    initialValue: theme.storeName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: onBg,
                        fontSize: 20,
                        fontWeight: FontWeight.w500),
                    cursorColor: onBg,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Título da loja',
                      hintStyle: TextStyle(color: onBg.withAlpha(120)),
                      border: InputBorder.none,
                    ),
                    onChanged: theme.setStoreName,
                  );
                }
                return Text(theme.storeName, style: TextStyle(color: onBg));
              },
            ),
            actions: <Widget>[
              Consumer2<UserManager, HomeManager>(
                builder: (_, userManager, homeManager, __) {
                  if (!userManager.can(Perm.home)) {
                    return const SizedBox.shrink();
                  }
                  if (homeManager.editing) {
                    return Row(
                      children: <Widget>[
                        if (homeManager.loading)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation(onBg),
                              ),
                            ),
                          )
                        else ...[
                          TextButton(
                            onPressed: () {
                              homeManager.discardEditing();
                              context.read<ThemeManager>().discard();
                            },
                            child: Text('Descartar',
                                style: TextStyle(color: onBg)),
                          ),
                          TextButton(
                            onPressed: () async {
                              await context.read<ThemeManager>().save();
                              await homeManager.saveEditing();
                              if (context.mounted &&
                                  homeManager.error != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(homeManager.error!),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            },
                            child: Text('Salvar',
                                style: TextStyle(color: onBg)),
                          ),
                        ],
                      ],
                    );
                  }
                  return IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: homeManager.enterEditing,
                  );
                },
              ),
              // Carrinho some no modo de edição.
              Consumer<HomeManager>(
                builder: (_, homeManager, __) {
                  if (homeManager.editing) return const SizedBox.shrink();
                  return IconButton(
                    icon: const Icon(Icons.shopping_cart),
                    onPressed: () => Navigator.of(context).pushNamed('/cart'),
                  );
                },
              ),
            ],
          ),
          Consumer2<HomeManager, TenantManager>(
            builder: (_, homeManager, tenant, __) {
              final List<Widget> children = homeManager.sections
                  .map<Widget>((section) => SectionWidget(section))
                  .toList();

              if (homeManager.editing) {
                children.add(const AddSectionWidget());
              } else {
                // Quem vende (L41): sem os dados, não aparece.
                children.add(RodapeDaLoja(tenant.store?.vendedor));
              }

              // Em telas grandes (web), centraliza o conteúdo num limite de
              // largura para as imagens não ficarem gigantes.
              return SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
