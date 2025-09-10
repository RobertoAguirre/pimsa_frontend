import 'dart:convert' as convert;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Carga opcional del .env (para futura integración con Claude)
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // Ignorar si no existe en desarrollo
  }
  runApp(const PimsaChatApp());
}

class PimsaChatApp extends StatelessWidget {
  const PimsaChatApp({super.key});

  // Paleta aproximada inspirada en la imagen: azul marino + dorado
  static const Color _primary = Color(0xFF0B1F3A); // azul marino
  static const Color _accent = Color(0xFFF2A900);  // dorado

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: _primary,
      secondary: _accent,
    );

    return MaterialApp(
      title: 'PIMSA Asistente',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        appBarTheme: AppBarTheme(
          backgroundColor: colorScheme.primary,
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.secondary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        // El fondo final será un gradiente aplicado en el body
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
        ),
      ),
      home: const ChatScreen(),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class Message {
  final String text;
  final bool fromUser;
  Message(this.text, this.fromUser);
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<Message> _messages = <Message>[
    Message(
      'Hola, soy tu asistente PIMSA. ¿En qué puedo ayudarte hoy? \n\nPuedo orientarte sobre precios, planes, trámites, coberturas y más.',
      false,
    ),
  ];
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _messages.add(Message(text, true));
      _controller.clear();
      _sending = true;
    });

    String reply;
    try {
      reply = await _callClaude(text);
    } catch (e) {
      // Fallback muy simple si falla la API
      // Log de error para diagnosticar si cae al mock
      // ignore: avoid_print
      print('[chat] _callClaude() failed -> using mock. error=${e.toString()}');
      reply = await _mockReply(text);
    }

    if (!mounted) return;
    setState(() {
      _messages.add(Message(reply, false));
      _sending = false;
    });
  }

  // Respuestas simples para MVP — reemplazar con llamada real a Claude
  Future<String> _mockReply(String userText) async {
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final q = userText.toLowerCase();
    if (q.contains('precio') || q.contains('cotiza') || q.contains('cotización')) {
      return 'Para precios, necesito algunos datos: tipo de seguro (auto, vida, gastos médicos, etc.), edad y código postal en Chihuahua. ¿Me los compartes?';
    }
    if (q.contains('plan') || q.contains('cobertura')) {
      return 'Tenemos planes con coberturas básica, amplia y premium. Puedo explicarte diferencias y deducibles según el tipo de seguro.';
    }
    if (q.contains('trámite') || q.contains('requisito') || q.contains('sinies')) {
      return 'Para trámites y siniestros, puedo guiarte paso a paso: reporte, documentación y tiempos de respuesta. ¿Qué trámite necesitas realizar?';
    }
    if (q.contains('contacto') || q.contains('tel') || q.contains('whats')) {
      return 'Con gusto te contacto con un asesor. Comparte tu nombre y teléfono, o indícame si prefieres WhatsApp.';
    }
    if (q.contains('horario') || q.contains('ubicación') || q.contains('dirección')) {
      return 'Nuestro horario y atención varían por canal. ¿Prefieres atención en línea o presencial en Chihuahua?';
    }
    return 'Puedo ayudarte con precios, planes y trámites. Cuéntame un poco más para orientarte mejor.';
  }

  // Llamada real a Claude: usa backend si BACKEND_URL está definido; si no, llama directo a Anthropic
  Future<String> _callClaude(String userText) async {
    // Construimos prompt del sistema (en español, tono formal, PIMSA)
    final system = _buildSystemPrompt();

    // Tomamos el historial reciente para dar contexto
    final messages = _buildClaudeMessages(userText);

    final backendUrl = dotenv.env['BACKEND_URL'];
    if (backendUrl != null && backendUrl.isNotEmpty) {
      // Llamada al backend propio
      final uri = Uri.parse(
          backendUrl.endsWith('/') ? '${backendUrl}api/claude' : '$backendUrl/api/claude');
      final payload = {
        'model': 'claude-3-5-sonnet-latest',
        'max_tokens': 512,
        'temperature': 0.3,
        'system': system,
        'messages': messages,
      };
      final t0 = DateTime.now();
      // ignore: avoid_print
      print('[chat] calling backend: url=${uri.toString()} system_len=${system.length} msgs=${messages.length}');
      final res = await http.post(
        uri,
        headers: {'content-type': 'application/json'},
        body: convert.jsonEncode(payload),
      );
      // ignore: avoid_print
      print('[chat] backend responded status=${res.statusCode} latency_ms=${DateTime.now().difference(t0).inMilliseconds}');
      if (res.statusCode < 200 || res.statusCode >= 300) {
        // ignore: avoid_print
        print('[chat] backend error body_len=${res.body.length}');
        throw Exception('Backend error ${res.statusCode}: ${res.body}');
      }
      final data = convert.jsonDecode(res.body) as Map<String, dynamic>;
      final text = (data['text'] as String?)?.trim();
      return (text == null || text.isEmpty)
          ? 'Lo siento, no pude generar una respuesta en este momento.'
          : text;
    }

    // Sin backend: no llamar directo a Anthropic desde Web por seguridad.
    // Lanzamos excepción para que el flujo superior use el mock de forma segura.
    throw Exception('Backend no configurado (falta BACKEND_URL).');
  }

  String _buildSystemPrompt() {
    final kb = _companyKB();
    return [
      'Eres un asistente virtual de PIMSA — Previsión Integral de México, Agente de Seguros., con sede en el Complejo Industrial El Saucito, Chihuahua, CHIH, México. Inicio de operaciones: 21/06/1995.',
      'Rol: Orientar a clientes sobre seguros y fianzas (personas y empresas), trámites y siniestros. Sé claro, cordial, profesional y conciso (español neutro MX). Usa listas breves cuando ayude a la claridad.',
      'Cotizaciones: pide datos mínimos (ramo, edad, CP, uso del bien, suma asegurada estimada, etc.) y aclara que montos exactos requieren datos completos y revisión de aseguradoras. Evita inventar precios; puedes dar rangos orientativos.',
      'Contacto: si solicitan atención, pide nombre y teléfono/WhatsApp para canalizar con un asesor de PIMSA.',
      'Siniestros: prioriza seguridad personal, luego reporte inmediato a la aseguradora y guía de documentación. Puedes referir al sitio de PIMSA para flujos y enlaces de reporte.',
      'Conocimiento de empresa y guías (resumen):\n$kb',
      'Si hay dudas o falta precisión, responde de forma útil pero prudente y ofrece canalizar a un asesor.',
      'FAQs: https://pimsaseguros.com/frequent-questions',
    ].join('\n');
  }

  String _companyKB() {
    return [
      '- Identidad: PIMSA se dedica a asesoría y corretaje de seguros y fianzas para individuos y empresas; ~30 años de experiencia y >55,000 asegurados en MX, EUA y C.A.',
      '- Red: Trabaja con ~35 aseguradoras líderes (ej.: Afirme, AIG, Allianz, AXA, GNP, HDI, MAPFRE, MetLife, Quálitas, Sura, Zurich, CHUBB, etc.) y 6 afianzadoras (Aserta, Berkley, CHUBB, Insurgentes, Sofimex, Tokio Marine). Miembro de Brokerslink (atención internacional en >100 países).',
      '- Filosofía: Misión de servicio eficiente, cálido y oportuno; visión de liderazgo con innovación digital y mejora continua; valores: respeto, trabajo en equipo, honestidad, excelencia, confianza, empatía.',
      '- Calidad: Política de calidad enfocada en asesoría en contratación y siniestros con personal capacitado y sistema de gestión ISO 9001:2015 (AENOR). También CRM (The National Alliance) en riesgo/intermediación/siniestros.',
      '- Líneas de negocio: Personas (gastos médicos, autos, hogar, vida); Empresas (beneficios a empleados, descuentos por nómina, domiciliación).',
      '- Diferenciadores: Contratación ágil (p.ej. <5 minutos en algunos ramos), asesoría en siniestros complejos, credenciales electrónicas válidas, plataforma empresarial para administrar seguros/fianzas/beneficios y PIMSA App para clientes.',
      '- Siniestros (guía general): 1) Prioriza tu seguridad y la de terceros; 2) Reporta a tu aseguradora de inmediato (línea 800 o canales digitales); 3) Reúne evidencia y documentos (póliza, placas, licencia, fotos, reporte, factura, etc. según ramo); 4) Sigue instrucciones del ajustador; 5) Conserva comprobantes para reembolso. Para flujos detallados y contactos, consultar recursos de PIMSA.',
    ].join('\n');
  }

  List<Map<String, dynamic>> _buildClaudeMessages(String userText) {
    // Incluimos hasta ~10 mensajes previos para contexto
    final List<Message> recent = _messages.length > 10
        ? _messages.sublist(_messages.length - 10)
        : List.of(_messages);

    final List<Map<String, dynamic>> msgs = [];
    for (final m in recent) {
      msgs.add({
        'role': m.fromUser ? 'user' : 'assistant',
        'content': [
          {'type': 'text', 'text': m.text},
        ],
      });
    }

    // Agregamos el mensaje actual del usuario al final
    msgs.add({
      'role': 'user',
      'content': [
        {'type': 'text', 'text': userText},
      ],
    });

    return msgs;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.support_agent, size: 22, color: Colors.white),
            const SizedBox(width: 8),
            const Text('PIMSA Asistente', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: PimsaChatApp._accent.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text('BETA', style: TextStyle(color: PimsaChatApp._primary, fontSize: 11, letterSpacing: 1)),
            ),
          ],
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF071528), Color(0xFF0B1F3A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final m = _messages[index];
                final align = m.fromUser ? Alignment.centerRight : Alignment.centerLeft;
                final bubbleColor = m.fromUser ? scheme.primary : Colors.white;
                final textColor = m.fromUser ? Colors.white : const Color(0xFF0B1F3A);
                return Align(
                  alignment: align,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    constraints: const BoxConstraints(maxWidth: 720),
                    decoration: BoxDecoration(
                      color: bubbleColor,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(14),
                        topRight: const Radius.circular(14),
                        bottomLeft: Radius.circular(m.fromUser ? 14 : 4),
                        bottomRight: Radius.circular(m.fromUser ? 4 : 14),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        )
                      ],
                      border: m.fromUser
                          ? null
                          : Border.all(color: PimsaChatApp._accent.withValues(alpha: 0.35)),
                    ),
                    child: Text(m.text, style: TextStyle(color: textColor, height: 1.35)),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      enabled: !_sending,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Escribe tu mensaje... (Ej.: precios, planes, trámites)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Theme.of(context).colorScheme.onSecondary,
                              ),
                            ),
                          )
                        : const Icon(Icons.send, size: 18),
                    label: Text(_sending ? 'Enviando...' : 'Enviar'),
                  ),
                ],
              ),
            ),
          )
        ],
      ),
      ),
    );
  }
}
