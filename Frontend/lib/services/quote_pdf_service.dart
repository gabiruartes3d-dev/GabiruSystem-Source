import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';
import 'package:printing/printing.dart';

import 'quote_naming.dart';
import 'quote_pdf_builder.dart';

class QuotePdfService {
  const QuotePdfService._();

  static Future<Uint8List> build({
    required Map<String, dynamic> quote,
    Map<String, dynamic>? client,
    Map<String, dynamic>? company,
    Map<String, dynamic>? marketplaceFee,
  }) async {
    Uint8List? logoBytes;
    Uint8List? regularFontBytes;
    Uint8List? boldFontBytes;
    try {
      final data = await rootBundle.load('assets/brand_logo.png');
      logoBytes = data.buffer.asUint8List();
    } catch (_) {
      logoBytes = null;
    }
    try {
      final regular = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final bold = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      regularFontBytes = regular.buffer.asUint8List();
      boldFontBytes = bold.buffer.asUint8List();
    } catch (_) {
      regularFontBytes = null;
      boldFontBytes = null;
    }
    return QuotePdfBuilder.build(
      quote: quote,
      client: client,
      company: company,
      marketplaceFee: marketplaceFee,
      logoBytes: logoBytes,
      regularFontBytes: regularFontBytes,
      boldFontBytes: boldFontBytes,
    );
  }

  static Future<bool> save({
    required Map<String, dynamic> quote,
    Map<String, dynamic>? client,
    Map<String, dynamic>? company,
    Map<String, dynamic>? marketplaceFee,
  }) async {
    final bytes = await build(
      quote: quote,
      client: client,
      company: company,
      marketplaceFee: marketplaceFee,
    );
    final fileName = quotePdfFileName(quote, client: client);
    // Android não oferece um seletor de local consistente em todos os aparelhos.
    // O painel nativo permite salvar em Arquivos ou encaminhar o PDF sem perder
    // o documento gerado.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await Printing.sharePdf(bytes: bytes, filename: fileName);
      return true;
    }
    final location = await getSaveLocation(
      suggestedName: fileName,
      confirmButtonText: 'Salvar',
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Documento PDF',
          extensions: ['pdf'],
          mimeTypes: ['application/pdf'],
        ),
      ],
    );
    if (location == null) return false;
    await XFile.fromData(
      bytes,
      name: fileName,
      mimeType: 'application/pdf',
    ).saveTo(location.path);
    return true;
  }

  static Future<void> print({
    required Map<String, dynamic> quote,
    Map<String, dynamic>? client,
    Map<String, dynamic>? company,
    Map<String, dynamic>? marketplaceFee,
  }) async {
    final bytes = await build(
      quote: quote,
      client: client,
      company: company,
      marketplaceFee: marketplaceFee,
    );
    await Printing.layoutPdf(
      name: quotePdfFileName(quote, client: client),
      onLayout: (_) async => bytes,
    );
  }
}
