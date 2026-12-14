import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta do CicloCerto. Azul profundo da marca + cores de status fixas
/// (seção 18.2 do plano). Status nunca aparece só por cor: sempre cor + ícone + texto.
abstract final class Cores {
  static const marca = Color(0xFF0D47A1);
  static const marcaClara = Color(0xFF1565C0);

  /// Só para enfeite (água do logotipo, fundos claros). Texto e ícone usam
  /// [aguaEscura]: o azul-piscina claro não tem contraste sobre branco.
  static const agua = Color(0xFF00ACC1);
  static const aguaEscura = Color(0xFF00747F);
  static const fundo = Color(0xFFF4F7FB);
  static const superficie = Colors.white;
  static const borda = Color(0xFFE3E9F2);

  // Textos: todos com contraste de pelo menos 4,5:1 sobre branco, sobre o
  // fundo do app e sobre os fundos claros de [fundoDe] (WCAG AA).
  static const texto = Color(0xFF14213D);
  static const textoSuave = Color(0xFF4F5E78);
  static const textoFraco = Color(0xFF58667F);

  /// Texto secundário sobre os fundos azuis (cronômetro, entrada).
  static const claroSuave = Color(0xFFE3EEFB);

  // Status (mesmo contraste: aparecem como texto em selos e cartões)
  static const livre = Color(0xFF2A7230);
  static const reservada = Color(0xFF955800);
  static const emUso = Color(0xFF1A62C4);
  static const pronta = Color(0xFF00747F);
  static const semRegistro = Color(0xFF6A1B9A);
  static const problema = Color(0xFFC62828);
  static const indisponivel = Color(0xFF5C5C5C);

  static Color fundoDe(Color c) => Color.alphaBlend(c.withValues(alpha: 0.10), Colors.white);

  /// Fundos em degradê dos cartões de destaque. Texto branco por cima.
  static const degradeMarca = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B3C8C), marca, Color(0xFF0C6E92)]);
  static const degradeUso = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [marca, emUso]);
  static const degradePronta = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF00626B), Color(0xFF007F8A)]);
}

/// Espaços, raios e pontos de quebra do app inteiro: morador, síndico,
/// tablet e plataforma usam os mesmos.
abstract final class Medidas {
  // Cantos
  static const raio = 20.0;
  static const raioMedio = 14.0;
  static const raioPequeno = 12.0;

  // Espaços
  static const espacoP = 8.0;
  static const espacoM = 12.0;
  static const espaco = 16.0;
  static const espacoG = 24.0;

  /// Entre um cartão e o próximo, nas listas.
  static const entreCartoes = 10.0;

  /// Espaço de dentro dos cartões.
  static const dentro = EdgeInsets.all(espaco);

  /// Margem de dentro das folhas que sobem do pé da tela.
  static const folha = EdgeInsets.fromLTRB(20, 0, 20, 20);

  /// Distância do conteúdo (títulos e cartões) até a borda da tela.
  static const margem = 16.0;
  static const margemLarga = 32.0;
  static double margemDe(BuildContext context) => MediaQuery.sizeOf(context).width >= breakTablet ? margemLarga : margem;

  /// Folga no fim das listas, para o último cartão não colar na borda.
  static const fimDaLista = 32.0;

  /// Menor alvo de toque.
  static const alvo = 44.0;

  static const larguraMaxConteudo = 1180.0;
  static const breakTablet = 720.0;
  static const breakDesktop = 1100.0;

  /// Celular deitado ou janela baixa: cabeçalhos e espaços encolhem.
  static bool baixa(BuildContext context) => MediaQuery.sizeOf(context).height < 500;

  /// Sombra dos cartões de destaque (os comuns usam só a borda).
  static List<BoxShadow> sombra(Color cor) => [BoxShadow(color: cor.withValues(alpha: 0.22), blurRadius: 20, offset: const Offset(0, 8))];
}

/// Contorno de quem navega pelo teclado (Tab), nos botões do tema.
WidgetStateProperty<BorderSide?> _contornoFoco(Color cor, {BorderSide? parado}) =>
    WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? BorderSide(color: cor, width: 3) : parado);

/// Botões menores, para as ações no cabeçalho das páginas.
ThemeData temaAcoes(ThemeData t) {
  final enxuto = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(Medidas.alvo, Medidas.alvo)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    textStyle: WidgetStatePropertyAll(GoogleFonts.nunito(fontSize: 14.5, fontWeight: FontWeight.w800)),
  );
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: enxuto.merge(t.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: enxuto.merge(t.outlinedButtonTheme.style)),
  );
}

ThemeData temaLavanderon() {
  final base = ColorScheme.fromSeed(
    seedColor: Cores.marca,
    primary: Cores.marca,
    secondary: Cores.agua,
    surface: Cores.superficie,
    error: Cores.problema,
  );
  final texto = GoogleFonts.nunitoTextTheme().apply(
    bodyColor: Cores.texto,
    displayColor: Cores.texto,
  );
  final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Medidas.raioPequeno));

  return ThemeData(
    useMaterial3: true,
    colorScheme: base,
    scaffoldBackgroundColor: Cores.fundo,
    textTheme: texto.copyWith(
      headlineLarge: texto.headlineLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineMedium: texto.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
      headlineSmall: texto.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: texto.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: texto.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: texto.labelLarge?.copyWith(fontWeight: FontWeight.w800),
      bodyMedium: texto.bodyMedium?.copyWith(height: 1.4),
      bodyLarge: texto.bodyLarge?.copyWith(height: 1.45),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Cores.fundo,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: Cores.texto),
      iconTheme: const IconThemeData(color: Cores.texto),
    ),
    cardTheme: CardThemeData(
      color: Cores.superficie,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Medidas.raio),
        side: const BorderSide(color: Cores.borda),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: forma,
        textStyle: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800),
      ).copyWith(side: _contornoFoco(Cores.texto)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: forma,
        foregroundColor: Cores.texto,
        textStyle: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800),
      ).copyWith(side: _contornoFoco(Cores.marca, parado: const BorderSide(color: Cores.borda, width: 1.5))),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: forma,
        minimumSize: const Size(Medidas.alvo, Medidas.alvo),
        textStyle: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800),
      ).copyWith(side: _contornoFoco(Cores.marca)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(Medidas.alvo, Medidas.alvo)).copyWith(side: _contornoFoco(Cores.marca)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Cores.texto,
        selectedForegroundColor: Cores.marca,
        selectedBackgroundColor: Cores.fundoDe(Cores.marca),
        side: const BorderSide(color: Color(0xFFB8C4D6)),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        textStyle: GoogleFonts.nunito(fontSize: 14.5, fontWeight: FontWeight.w800),
      ),
    ),
    focusColor: Cores.marca.withValues(alpha: 0.14),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Medidas.raioPequeno), borderSide: const BorderSide(color: Cores.borda)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Medidas.raioPequeno), borderSide: const BorderSide(color: Cores.borda, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Medidas.raioPequeno), borderSide: const BorderSide(color: Cores.marca, width: 2)),
      labelStyle: const TextStyle(color: Cores.textoSuave),
      hintStyle: const TextStyle(color: Cores.textoFraco),
      helperStyle: const TextStyle(color: Cores.textoSuave, fontSize: 12.5),
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: Cores.marca,
      side: const BorderSide(color: Cores.borda),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      // Altura fixa da linha: a Nunito chega depois da primeira tela, e a
      // pílula já medida com a letra provisória cortava o texto.
      labelStyle: GoogleFonts.nunito(
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w700,
        // Marcado, o fundo é azul-escuro: o texto precisa ser branco.
        color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : Cores.texto),
      ),
      secondaryLabelStyle: GoogleFonts.nunito(fontSize: 14, height: 1.4, fontWeight: FontWeight.w800, color: Colors.white),
      checkmarkColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Cores.fundoDe(Cores.marca),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => GoogleFonts.nunito(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
            color: s.contains(WidgetState.selected) ? Cores.marca : Cores.textoSuave,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? Cores.marca : Cores.textoSuave,
          )),
    ),
    dividerTheme: const DividerThemeData(color: Cores.borda, thickness: 1, space: 1),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Cores.texto,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Medidas.raioMedio)),
      contentTextStyle: GoogleFonts.nunito(color: Colors.white, fontWeight: FontWeight.w700),
    ),
  );
}
