import 'dart:math';
import 'dart:typed_data';
import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;


import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'audio_helper.dart';



void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0xFF121518), // Barra superior (hora/bateria)
      statusBarIconBrightness: Brightness.light, // Ícones brancos no topo
      systemNavigationBarColor: Color(0xFF121518), // Barra inferior (botões Android)
      systemNavigationBarIconBrightness: Brightness.light, // Ícones brancos embaixo
    ),
  );

  if (_suportaAds()) {
    MobileAds.instance.initialize();
  }

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('pt'), Locale('en')],
      path: 'assets/translations',
      fallbackLocale: const Locale('pt'),
      child: const ReflexoesSerenasApp(),
    ),
  );
}


/// true em Android/iOS nativos. Falso em Web/Desktop.
bool _suportaAds() =>
    !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);


/// Drone estilo Tanpura / Taça Tibetana em 136.1 Hz (OM) sem voz e sem estalos
Uint8List _gerarOndaDroneGrave(void _) {
  const int sampleRate = 44100;
  const int duracaoSegundos = 60;
  const int numSamples = sampleRate * duracaoSegundos;

  const double fBase1 = 136.1;
  const double fBase2 = 136.6;
  const double fQuinta = 204.15;
  const double fOitava = 272.2;
  const double fSub = 68.05;

  final ByteData buffer = ByteData(44 + numSamples * 2);

  void writeString(int offset, String s) {
    for (int i = 0; i < s.length; i++) {
      buffer.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  writeString(0, 'RIFF');
  buffer.setUint32(4, 36 + numSamples * 2, Endian.little);
  writeString(8, 'WAVE');
  writeString(12, 'fmt ');
  buffer.setUint32(16, 16, Endian.little);
  buffer.setUint16(20, 1, Endian.little);
  buffer.setUint16(22, 1, Endian.little);
  buffer.setUint32(24, sampleRate, Endian.little);
  buffer.setUint32(28, sampleRate * 2, Endian.little);
  buffer.setUint16(32, 2, Endian.little);
  buffer.setUint16(34, 16, Endian.little);
  writeString(36, 'data');
  buffer.setUint32(40, numSamples * 2, Endian.little);

  // Fade suave de 2 segundos nas pontas para o cruzamento (crossfade) entre _playerA e _playerB
  const int fadeSamples = sampleRate * 2;

  for (int i = 0; i < numSamples; i++) {
    final double t = i / sampleRate;
    final double respiracao = 0.88 + 0.12 * sin(2 * pi * 0.05 * t);

    final double corp1 = sin(2 * pi * fBase1 * t) * 0.36;
    final double corp2 = sin(2 * pi * fBase2 * t) * 0.28;
    final double quinta = sin(2 * pi * fQuinta * t) * 0.18;
    final double oitava = sin(2 * pi * fOitava * t) * 0.08;
    final double sub = sin(2 * pi * fSub * t) * 0.10;

    double amostra =
        (corp1 + corp2 + quinta + oitava + sub) * respiracao * 0.92;

    if (i < fadeSamples) {
      amostra *= i / fadeSamples;
    } else if (i > numSamples - fadeSamples) {
      amostra *= (numSamples - i) / fadeSamples;
    }

    final int valorInt16 =
    (amostra * 32767).clamp(-32768, 32767).toInt();

    buffer.setInt16(44 + i * 2, valorInt16, Endian.little);
  }

  return buffer.buffer.asUint8List();
}

class ReflexoesSerenasApp extends StatelessWidget {
  const ReflexoesSerenasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => context.tr('app_title'),
      debugShowCheckedModeBanner: false,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121518),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFC5A880),
          surface: Color(0xFF1A1E23),
          onSurface: Color(0xFFE6E1D6),
        ),
        useMaterial3: true,
      ),
      home: const ContemplacaoPage(),
    );
  }
}

class ContemplacaoPage extends StatefulWidget {
  const ContemplacaoPage({super.key});

  @override
  State<ContemplacaoPage> createState() => _ContemplacaoPageState();
}

class _ContemplacaoPageState extends State<ContemplacaoPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  final Stopwatch _stopwatch = Stopwatch();
  final AudioPlayer _playerA = AudioPlayer();
  final AudioPlayer _playerB = AudioPlayer();
  final FocusNode _focusNode = FocusNode();

  Timer? _loopTimer;
  bool _usandoA = true;
  Source? _fonteAudio;

  BannerAd? _bannerAd;
  bool _bannerCarregado = false;

  final List<Map<String, String>> _frases = [];
  String? _idiomaCarregado;

  int _microssegundosAtuais = 0;
  int _valorCapturado = 0;

  bool _estaCorrendo = true;
  bool _somAtivo = !kIsWeb;
  bool _aCarregar = true;
  int? _indiceEscolhido;

  bool _estavaCorrendoAntesDoPause = false;

  String get _adUnitId {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'ca-app-pub-3940256099942544/6300978111';
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      return 'ca-app-pub-3940256099942544/2934735716';
    }
    return '';
  }

  int get _cincoDigitos => (_microssegundosAtuais ~/ 100) % 100000;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _iniciarZumbidoGrave();
    _carregarBannerSutil();

    _ticker = createTicker((_) {
      if (_estaCorrendo && !_aCarregar) {
        setState(() {
          _microssegundosAtuais = _stopwatch.elapsedMicroseconds;
        });
      }
    });
    _ticker.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final langCode = context.locale.languageCode;
    if (_idiomaCarregado != langCode) {
      _idiomaCarregado = langCode;
      _carregarFrases(langCode);
    }
  }


  // ---------------------------------------------------------------------------
  // Ciclo de vida da app
  // ---------------------------------------------------------------------------


  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      // App foi para background: pausa cronómetro e áudio.
        _estavaCorrendoAntesDoPause = _estaCorrendo;
        _stopwatch.stop();
        if (_somAtivo) {
          _playerA.pause();
          _playerB.pause();
        }
        break;


      case AppLifecycleState.resumed:
      // App voltou ao primeiro plano: retoma se estava a correr.
        if (_estavaCorrendoAntesDoPause && !_aCarregar) {
          _stopwatch.start();
        }
        if (_somAtivo) {
          _playerA.resume();
          _playerB.resume();
        }
        _estavaCorrendoAntesDoPause = false;
        break;

      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      // Ignorado intencionalmente: em iOS "inactive" dispara em casos
      // triviais (notificação, chamada). Só "paused" interessa aqui.
        break;
    }
  }


  // ---------------------------------------------------------------------------
  // Parser de assets/frases.md
  // Formato: "N. **Título.** Corpo"
  // ---------------------------------------------------------------------------


  Future<void> _carregarFrases(String langCode) async {
    final ficheiro =
    langCode == 'en' ? 'assets/Frases_en.md' : 'assets/Frases_pt.md';
    try {
      final raw = await rootBundle.loadString(ficheiro);


      final normalizado = raw.replaceAllMapped(
        RegExp(r'(?<!\n)\s*(\d+\.\s+\*\*)'),
            (m) => '\n\n${m.group(1)}',
      );


      final regex = RegExp(
        r'\d+\.\s+\*\*(.+?)\*\*\s*(.*?)(?=\n\n\d+\.|\s*$)',
        dotAll: true,
      );


      final novasFrases = <Map<String, String>>[];
      for (final m in regex.allMatches(normalizado)) {
        final titulo = m.group(1)!.trim().replaceAll(RegExp(r'\s+'), ' ');
        final corpo = m.group(2)!.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (titulo.isNotEmpty) {
          novasFrases.add({'titulo': titulo, 'corpo': corpo});
        }
      }


      if (!mounted) return;
      setState(() {
        _frases
          ..clear()
          ..addAll(novasFrases);
        if (_frases.isEmpty) _adicionarFraseFallback();
        if (_aCarregar) {
          _aCarregar = false;
          _stopwatch.start();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _frases.clear();
        _adicionarFraseFallback();
        if (_aCarregar) {
          _aCarregar = false;
          _stopwatch.start();
        }
      });
    }
  }


  void _adicionarFraseFallback() {
    _frases.add({
      'titulo': context.tr('fallback_title'),
      'corpo': context.tr('fallback_body'),
    });
  }

  Future<void> _alternarIdioma() async {
    final novoLocale = context.locale.languageCode == 'pt'
        ? const Locale('en')
        : const Locale('pt');
    await context.setLocale(novoLocale);
  }


  // ---------------------------------------------------------------------------
  // Banner discreto no rodapé
  // ---------------------------------------------------------------------------


  void _carregarBannerSutil() {
    if (!_suportaAds()) return;


    _bannerAd = BannerAd(
      adUnitId: _adUnitId,
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) return;
          setState(() => _bannerCarregado = true);
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('Falha ao carregar banner: $err');
          ad.dispose();
        },
      ),
    )..load();
  }


  // ---------------------------------------------------------------------------
  // Drone 136,1 Hz + harmónica 204,15 Hz + sub-grave
  // ---------------------------------------------------------------------------
  Future<void> _iniciarZumbidoGrave() async {
    try {
      _fonteAudio = await prepararFonteAudio(_gerarOndaDroneGrave);
      if (!mounted || _fonteAudio == null) return;

      // Na Web não precisa configurar AudioContext de Android/iOS
      if (!kIsWeb) {
        final audioContext = AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.mixWithOthers},
          ),
        );

        await _playerA.setAudioContext(audioContext);
        await _playerB.setAudioContext(audioContext);
      }

      await _playerA.setReleaseMode(ReleaseMode.stop);
      await _playerB.setReleaseMode(ReleaseMode.stop);
      await _playerA.setVolume(1.0);
      await _playerB.setVolume(1.0);

      // Inicia o primeiro ciclo (em navegadores pode exigir interação antes)
      // Só arranca o áudio se o som estiver ativo.
      // Em Web _somAtivo começa false → aguarda o gesto do utilizador.
      if (_somAtivo) {
        await _playerA.play(_fonteAudio!);
      }
    } catch (e) {
      debugPrint('Áudio aguardando interação do usuário na Web: $e');
    }

    _loopTimer = Timer.periodic(const Duration(seconds: 58), (_) async {
      if (!_somAtivo || !mounted || _fonteAudio == null) return;
      if (!kIsWeb &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }

      try {
        if (_usandoA) {
          await _playerB.stop();
          await _playerB.play(_fonteAudio!);
        } else {
          await _playerA.stop();
          await _playerA.play(_fonteAudio!);
        }
        _usandoA = !_usandoA;
      } catch (_) {}
    });
  }

  Future<void> _alternarSom() async {
    try {
      if (_somAtivo) {
        await _playerA.pause();
        await _playerB.pause();
      } else {
        // Em Web, o resume() falha se nunca houve play() com sucesso.
        // Como o clique do utilizador é um gesto, o play() desbloqueia o áudio.
        if (kIsWeb && _fonteAudio != null) {
          if (_usandoA) {
            await _playerA.play(_fonteAudio!);
          } else {
            await _playerB.play(_fonteAudio!);
          }
        } else {
          if (_usandoA) {
            await _playerA.resume();
          } else {
            await _playerB.resume();
          }
        }
      }
    } catch (e) {
      debugPrint('Erro ao alternar som: $e');
    }
    setState(() => _somAtivo = !_somAtivo);
  }


  // ---------------------------------------------------------------------------
  // Captura + sorteio
  // ---------------------------------------------------------------------------

  void _pararEExtrairFrase() {
    if (!_estaCorrendo || _aCarregar || _frases.isEmpty) return;


    _stopwatch.stop();
    final int microsReais = _stopwatch.elapsedMicroseconds;


    // Valor visual: 5 dígitos, 10.000 estados (passo de 10)
    final int valorVisual = (microsReais ~/ 100) % 100000;


    // Sorteio: usa microssegundos reais para distribuição uniforme
    // sobre TODAS as frases (evita o viés do passo de 10).
    final int indice = microsReais % _frases.length;


    setState(() {
      _estaCorrendo = false;
      _microssegundosAtuais = microsReais;
      _valorCapturado = valorVisual;
      _indiceEscolhido = indice;
    });
  }


  void _reiniciar() {
    setState(() {
      _estaCorrendo = true;
      _indiceEscolhido = null;
      _stopwatch.reset();
      _stopwatch.start();
    });
  }


  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _loopTimer?.cancel();
    _ticker.dispose();
    _stopwatch.stop();
    _playerA.dispose();
    _playerB.dispose();
    _bannerAd?.dispose();
    _focusNode.dispose();
    super.dispose();
  }


  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------


  @override
  Widget build(BuildContext context) {
    final fraseSelecionada =
    _indiceEscolhido != null ? _frases[_indiceEscolhido!] : null;


    final int valorNoMostrador =
    _estaCorrendo ? _cincoDigitos : _valorCapturado;


    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.space) {
          _estaCorrendo ? _pararEExtrairFrase() : _reiniciar();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          title: const Text(
            'LOGOS', // ou context.tr('app_title').toUpperCase()
            style: TextStyle(
              fontSize: 26,
              letterSpacing: 8.0,
              fontWeight: FontWeight.w400,
              color: Color(0xFFC5A880),
            ),
          ),

          actions: [
            TextButton(
              onPressed: _alternarIdioma,
              child: Text(
                context.locale.languageCode.toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFFC5A880),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 16.0),
              child: IconButton(
                tooltip: _somAtivo
                    ? context.tr('tooltip_mute')
                    : context.tr('tooltip_unmute'),
                onPressed: _alternarSom,
                icon: Icon(
                  _somAtivo
                      ? Icons.volume_up_rounded
                      : Icons.volume_off_rounded,
                  color: const Color(0xFF9AA5B1),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: const Color(0xFFC5A880).withValues(alpha: 0.25),
                width: 1.0,
              ),
            ),
            child: Center(
            child: _aCarregar
                ? const CircularProgressIndicator(
              color: Color(0xFFC5A880),
              strokeWidth: 2.0,
            )
                : SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 28,
                vertical: 16,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // 1. Adicione a sua imagem transparente aqui:
                    Image.asset(
                      'assets/images/8998-removebg-preview.png',
                      width: 240,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 16),

                    Text(
                      context.tr('present_time'),
                      style: const TextStyle(
                      letterSpacing: 3.5,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF88929B),
                      ),
                    ),
                    const SizedBox(height: 16),


                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1E23),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _estaCorrendo
                              ? const Color(0xFF2C333A)
                              : const Color(0xFFC5A880)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        valorNoMostrador.toString().padLeft(5, '0'),
                        style: TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.w300,
                          fontFamily: 'monospace',
                          letterSpacing: 4.0,
                          color: _estaCorrendo
                              ? const Color(0xFFB8C0C8)
                              : const Color(0xFFC5A880),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _estaCorrendo
                          ? context.tr('instruction_running')
                          : context.tr(
                        'instruction_captured',
                        args: [
                          _valorCapturado
                              .toString()
                              .padLeft(5, '0')
                        ],
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF7B848E),
                      ),
                    ),
                    const SizedBox(height: 36),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      child: fraseSelecionada != null
                          ? Container(
                        key: ValueKey(_indiceEscolhido),
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1E23),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: const Color(0xFF2B3138),
                          ),
                        ),
                        child: RichText(
                          textAlign: TextAlign.left,
                          text: TextSpan(
                            style: const TextStyle(
                              fontSize: 18,
                              height: 1.75,
                              color: Color(0xFFD5CFC4),
                            ),
                            children: [
                              TextSpan(
                                text:
                                '${fraseSelecionada['titulo']} ',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFF3EFE6),
                                ),
                              ),
                              TextSpan(
                                text: fraseSelecionada['corpo'],
                              ),
                            ],
                          ),
                        ),
                      )
                          : const SizedBox(height: 20),
                    ),
                    const SizedBox(height: 40),


                    OutlinedButton(
                      onPressed: _estaCorrendo
                          ? _pararEExtrairFrase
                          : _reiniciar,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 36,
                          vertical: 18,
                        ),
                        backgroundColor: _estaCorrendo
                            ? const Color(0xFFC5A880)
                            .withValues(alpha: 0.12)
                            : Colors.transparent,
                        side: BorderSide(
                          color: _estaCorrendo
                              ? const Color(0xFFC5A880)
                              : const Color(0xFF4A535E),
                          width: 1.2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      child: Text(
                        _estaCorrendo
                            ? context.tr('btn_collect')
                            : context.tr('btn_new'),
                        style: TextStyle(
                          fontSize: 15,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w500,
                          color: _estaCorrendo
                              ? const Color(0xFFE5CFA8)
                              : const Color(0xFFB0B8C1),
                        ),
                      ),
                    )
                  ],
                ),
              ),
            ),
          ),
        ),
        ),
        // Banner estreito e sutil ancorado no rodapé, sem sobrepor o conteúdo
        bottomNavigationBar: _bannerCarregado && _bannerAd != null
            ? SafeArea(
          child: Container(
            height: _bannerAd!.size.height.toDouble() + 8,
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            decoration: const BoxDecoration(
              color: Color(0xFF0E1013),
              border: Border(
                top: BorderSide(color: Color(0xFF1F242A), width: 1),
              ),
            ),
            alignment: Alignment.center,
            child: SizedBox(
              width: _bannerAd!.size.width.toDouble(),
              height: _bannerAd!.size.height.toDouble(),
              child: AdWidget(ad: _bannerAd!),
            ),
          ),
        )
            : null,
      ),
    );
  }
}