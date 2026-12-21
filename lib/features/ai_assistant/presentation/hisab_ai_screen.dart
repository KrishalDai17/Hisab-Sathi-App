import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/id_generator.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../data/speech_to_text_service.dart';
import '../data/text_to_speech_service.dart';
import '../domain/ai_models.dart';
import '../domain/nepali_nlp_utils.dart';

class HisabAiScreen extends ConsumerStatefulWidget {
  const HisabAiScreen({super.key});

  @override
  ConsumerState<HisabAiScreen> createState() => _HisabAiScreenState();
}

class _HisabAiScreenState extends ConsumerState<HisabAiScreen> {
  final _textCtrl = TextEditingController();
  final _transcriptionCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final List<AiConversationMessage> _messages = [];
  String? _sessionId;
  AiLanguageMode _languageMode = AiLanguageMode.mixed;

  bool _isProcessing = false;
  bool _isListening = false;
  bool _hasTranscriptionPreview = false;
  bool _micPermissionDenied = false;
  bool _micPermanentlyDenied = false;
  double _soundLevel = 0;

  bool _ttsEnabled = true;
  double _ttsRate = 0.95;
  bool _isSpeaking = false;
  SttCapabilities? _sttCaps;
  TtsCapabilities? _ttsCaps;
  String? _voiceBannerError;

  static const List<String> _suggestedPrompts = [
    'आजको खर्च कति भयो?',
    'यो महिनाको आम्दानी कति छ?',
    'Ram को बाँकी उधारो कति छ?',
    'Add a new expense.',
    'Show my monthly profit.',
    'कुन category मा सबैभन्दा धेरै खर्च भयो?',
  ];

  late final SpeechToTextService _sttService;
  late final TextToSpeechService _ttsService;

  @override
  void initState() {
    super.initState();
    _sttService = ref.read(speechToTextServiceProvider);
    _ttsService = ref.read(textToSpeechServiceProvider);
    _initAssistant();
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _transcriptionCtrl.dispose();
    _scrollCtrl.dispose();
    _sttService.cancelListening();
    _ttsService.stop();
    super.dispose();
  }

  Future<void> _initAssistant() async {
    final aiService = ref.read(aiAssistantServiceProvider);
    final ws = await ref.read(activeWorkspaceProvider.future);
    final sid = await aiService.startOrEnsureSession(
      workspaceId: ws.id,
      languageCode: 'ne',
    );
    final tts = ref.read(textToSpeechServiceProvider);
    final ttsCaps = await tts.checkVoiceSupport();

    if (!mounted) return;
    setState(() {
      _sessionId = sid;
      _ttsCaps = ttsCaps;
      if (_messages.isEmpty) {
        _messages.add(
          AiConversationMessage(
            id: IdGenerator.nextUuid(),
            isUser: false,
            text:
                'नमस्ते! म Hisab AI हुँ। तपाईं नेपाली वा English मा खर्च, आम्दानी, उधारो, बिक्री वा हिसाबको प्रश्न सोध्न सक्नुहुन्छ।',
            timestamp: DateTime.now(),
            isNepali: true,
          ),
        );
      }
    });
  }

  AiActionDraft? get _latestPendingDraft {
    for (final m in _messages.reversed) {
      final d = m.draft;
      if (d != null && d.status == AiDraftStatus.pendingConfirmation) {
        return d;
      }
    }
    return null;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isProcessing) return;

    final aiService = ref.read(aiAssistantServiceProvider);
    final sid = _sessionId ??
        await aiService.startOrEnsureSession(
          workspaceId: (await ref.read(activeWorkspaceProvider.future)).id,
        );
    _sessionId = sid;

    final bizWsId = ref.read(selectedBusinessWorkspaceIdProvider);

    setState(() {
      _voiceBannerError = null;
      _hasTranscriptionPreview = false;
      _transcriptionCtrl.clear();
      _textCtrl.clear();
      _isProcessing = true;
      _messages.add(
        AiConversationMessage(
          id: IdGenerator.nextUuid(),
          isUser: true,
          text: trimmed,
          timestamp: DateTime.now(),
          isNepali: NepaliNlpUtils.containsDevanagari(trimmed),
        ),
      );
    });
    _scrollToBottom();

    try {
      final pending = _latestPendingDraft;
      final reply = await aiService.processUserMessage(
        sessionId: sid,
        userInput: trimmed,
        languageMode: _languageMode,
        pendingDraft: pending,
        selectedBusinessWorkspaceId: bizWsId,
      );

      if (!mounted) return;
      setState(() {
        // Mark older superseded pending drafts visually when replaced
        if (reply.draft != null && pending != null && reply.draft!.id != pending.id) {
          for (var i = 0; i < _messages.length; i++) {
            final oldDraft = _messages[i].draft;
            if (oldDraft != null && oldDraft.id == pending.id) {
              _messages[i] = _messages[i].copyWith(
                draft: oldDraft.copyWith(status: AiDraftStatus.superseded),
              );
            }
          }
        }
        _messages.add(reply);
      });
      _scrollToBottom();

      if (_ttsEnabled) {
        await _speakText(reply.text, isNepali: reply.isNepali);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          AiConversationMessage(
            id: IdGenerator.nextUuid(),
            isUser: false,
            text: 'Could not process request. Please try again or enter manually.',
            timestamp: DateTime.now(),
            errorText: e.toString(),
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _speakText(String text, {required bool isNepali}) async {
    final tts = ref.read(textToSpeechServiceProvider);
    if (!tts.isEnabled) return;
    setState(() => _isSpeaking = true);
    final res = await tts.speak(text, isNepali: isNepali);
    if (!mounted) return;
    if (!res.spoken && res.reason == 'nepali_voice_unavailable') {
      // Honest handling when OS lacks a Nepali TTS pack.
      setState(() {
        _isSpeaking = false;
        _voiceBannerError =
            'Nepali voice pack is not installed on this device; showing text response.';
      });
    } else if (!res.spoken) {
      setState(() => _isSpeaking = false);
    }
  }

  Future<void> _stopSpeaking() async {
    await ref.read(textToSpeechServiceProvider).stop();
    if (mounted) setState(() => _isSpeaking = false);
  }

  Future<void> _toggleMicrophone() async {
    final stt = ref.read(speechToTextServiceProvider);
    if (_isListening) {
      await stt.stopListening();
      if (!mounted) return;
      setState(() {
        _isListening = false;
        _hasTranscriptionPreview = _transcriptionCtrl.text.trim().isNotEmpty;
      });
      return;
    }

    await _stopSpeaking();
    final perm = await stt.requestMicrophonePermission();
    if (!mounted) return;
    if (perm != SttPermissionState.granted) {
      setState(() {
        _micPermissionDenied = true;
        _micPermanentlyDenied = perm == SttPermissionState.permanentlyDenied;
        _voiceBannerError = perm == SttPermissionState.unavailable
            ? 'Microphone recognition is unavailable here. You can type your command below.'
            : 'Microphone permission denied. Allow microphone access to use voice input, or type below.';
      });
      return;
    }

    _sttCaps ??= await stt.initialize();
    if (!mounted) return;
    if (_sttCaps == null || !_sttCaps!.isAvailable) {
      setState(() {
        _voiceBannerError = _sttCaps?.unavailableReason ??
            'Speech recognizer unavailable. Please type your command below.';
      });
      return;
    }

    final localeId = switch (_languageMode) {
      AiLanguageMode.nepali =>
        _sttCaps!.nepaliLocaleId ?? _sttCaps!.englishLocaleId ?? 'ne-NP',
      AiLanguageMode.mixed =>
        _sttCaps!.nepaliLocaleId ?? _sttCaps!.englishLocaleId ?? 'ne-NP',
      AiLanguageMode.english => _sttCaps!.englishLocaleId ?? 'en-US',
    };

    setState(() {
      _micPermissionDenied = false;
      _voiceBannerError = null;
      _isListening = true;
      _hasTranscriptionPreview = true;
      _transcriptionCtrl.clear();
    });

    await stt.startListening(
      localeId: localeId,
      onResult: (ev) {
        if (!mounted) return;
        setState(() {
          _transcriptionCtrl.text = ev.recognizedWords;
          _transcriptionCtrl.selection = TextSelection.fromPosition(
            TextPosition(offset: _transcriptionCtrl.text.length),
          );
          if (ev.isFinal) {
            _isListening = false;
          }
        });
      },
      onError: (msg) {
        if (!mounted) return;
        setState(() {
          _isListening = false;
          _voiceBannerError = msg;
        });
      },
      onSoundLevel: (level) {
        if (!mounted) return;
        setState(() => _soundLevel = level);
      },
    );
  }

  Future<void> _cancelListening() async {
    await ref.read(speechToTextServiceProvider).cancelListening();
    if (!mounted) return;
    setState(() {
      _isListening = false;
      _hasTranscriptionPreview = false;
      _transcriptionCtrl.clear();
    });
  }

  Future<void> _resolveAmbiguity(
    int messageIndex,
    AiActionDraft draft,
    AiAmbiguityOption option,
  ) async {
    final aiService = ref.read(aiAssistantServiceProvider);
    final updatedMsg = await aiService.resolveDraftSelection(
      draft: draft,
      selectedOption: option,
      languageMode: _languageMode,
    );
    if (!mounted) return;
    setState(() {
      _messages[messageIndex] = updatedMsg;
    });
    if (_ttsEnabled) {
      await _speakText(updatedMsg.text, isNepali: updatedMsg.isNepali);
    }
  }

  Future<void> _editDraftDialog(int messageIndex, AiActionDraft draft) async {
    final e = draft.entities;
    final amountCtrl = TextEditingController(
      text: e.amountPaisa != null
          ? (e.amountPaisa! / 100)
              .toStringAsFixed(e.amountPaisa! % 100 == 0 ? 0 : 2)
          : '',
    );
    final descCtrl = TextEditingController(text: e.description ?? '');
    var selectedDate = e.date;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Edit Action Preview'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount (NPR)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description / Notes'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: selectedDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (d != null) setDlg(() => selectedDate = d);
                },
                icon: const Icon(Icons.calendar_today_rounded, size: 16),
                label: Text(
                  'Date: ${DateFormat('yyyy-MM-dd').format(selectedDate)} (${NepaliNlpUtils.formatBs(selectedDate)})',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Update Preview'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final parsedPaisa = NprFormatter.parsePaisa(amountCtrl.text);
    if (parsedPaisa == null || parsedPaisa <= 0) return;

    final updatedEntities = e.copyWith(
      amountPaisa: parsedPaisa,
      paidAmountPaisa: e.isCredit ? 0 : parsedPaisa,
      description: descCtrl.text.trim().isEmpty
          ? e.description
          : descCtrl.text.trim(),
      date: selectedDate,
      bsDateLabel: NepaliNlpUtils.formatBs(selectedDate),
      isDateUncertain: false,
      missingFields: e.missingFields.where((f) => f != 'amount').toList(),
      clearAmbiguity: true,
    );

    final rebuilt = await ref.read(aiAssistantServiceProvider).rebuildUpdatedDraft(
          draft: draft,
          updatedEntities: updatedEntities,
        );
    if (!mounted) return;
    setState(() {
      _messages[messageIndex] = _messages[messageIndex].copyWith(draft: rebuilt);
    });
  }

  Future<void> _confirmDraft(int messageIndex, AiActionDraft draft) async {
    var highImpactOk = !draft.isHighImpact;
    if (draft.isHighImpact) {
      final confirmedExtra = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm High-Impact Transaction'),
          content: Text(
            'You are about to post ${draft.previewTitle} (${NprFormatter.format(draft.entities.amountPaisa ?? 0)}). Once posted, accounting entries cannot be silently deleted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Review Again'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm & Post'),
            ),
          ],
        ),
      );
      if (confirmedExtra != true) return;
      highImpactOk = true;
    }

    try {
      final resultText =
          await ref.read(aiAssistantServiceProvider).confirmAndExecuteDraft(
                draft,
                highImpactAcknowledged: highImpactOk,
              );
      if (!mounted) return;
      refreshBusinessModule(ref);
      setState(() {
        _messages[messageIndex] = _messages[messageIndex].copyWith(
          draft: draft.copyWith(
            status: AiDraftStatus.confirmed,
            confirmedAt: DateTime.now(),
          ),
        );
        _messages.add(
          AiConversationMessage(
            id: IdGenerator.nextUuid(),
            isUser: false,
            text: resultText,
            timestamp: DateTime.now(),
            isNepali: NepaliNlpUtils.containsDevanagari(resultText),
          ),
        );
      });
      _scrollToBottom();
      if (_ttsEnabled) {
        await _speakText(
          resultText,
          isNepali: NepaliNlpUtils.containsDevanagari(resultText),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _cancelDraft(int messageIndex, AiActionDraft draft) async {
    await ref.read(aiAssistantServiceProvider).cancelDraft(draft);
    if (!mounted) return;
    setState(() {
      _messages[messageIndex] = _messages[messageIndex].copyWith(
        draft: draft.copyWith(status: AiDraftStatus.cancelled),
      );
      _messages.add(
        AiConversationMessage(
          id: IdGenerator.nextUuid(),
          isUser: false,
          text: draft.entities.isNepaliPreferred
              ? 'यो कारोबार रद्द गरियो। खातामा केही बचत गरिएन।'
              : 'Cancelled. Nothing was saved to your accounts.',
          timestamp: DateTime.now(),
          isNepali: draft.entities.isNepaliPreferred,
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _openVoiceSettingsSheet() async {
    final tts = ref.read(textToSpeechServiceProvider);
    final caps = _ttsCaps ?? await tts.checkVoiceSupport();
    final sttCaps = _sttCaps;
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hisab AI Voice & Privacy', style: AppTypography.headlineMedium),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Speak AI Responses (Text-to-Speech)'),
                value: _ttsEnabled,
                onChanged: (v) {
                  tts.setEnabled(v);
                  setState(() => _ttsEnabled = v);
                  setSheet(() {});
                },
              ),
              Text(
                'Speech Speed: ${_ttsRate.toStringAsFixed(2)}x',
                style: AppTypography.titleSmall,
              ),
              Slider(
                min: 0.6,
                max: 1.4,
                divisions: 8,
                value: _ttsRate,
                onChanged: (v) {
                  tts.setSpeechRate(v);
                  setState(() => _ttsRate = v);
                  setSheet(() {});
                },
              ),
              const Divider(height: 18),
              Text(
                'Device Capabilities (Verified Locally):',
                style: AppTypography.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '• TTS Nepali (`ne-NP`): ${caps.nepaliSupported ? "Available" : "Not detected (text fallback active)"}',
                style: AppTypography.bodySmall,
              ),
              Text(
                '• TTS English (`en-US`): ${caps.englishSupported ? "Available" : "Unavailable / headless"}',
                style: AppTypography.bodySmall,
              ),
              Text(
                '• STT Nepali Locale: ${sttCaps?.supportsNepali == true ? sttCaps!.nepaliLocaleId : "Checked on mic tap"}',
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Privacy: Raw microphone audio is never stored. Transactions always require explicit preview confirmation.',
                style: AppTypography.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: Column(
        children: [
          // Forest Emerald AI Header matching Reference Screenshot #5
          Container(
            padding: EdgeInsets.fromLTRB(
              12,
              MediaQuery.paddingOf(context).top + 8,
              12,
              14,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.aiBackgroundTop,
                  AppColors.aiBackgroundBottom,
                ],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: AppColors.surfaceWhite,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            'Hisab AI',
                            style: AppTypography.headlineMedium.copyWith(
                              color: AppColors.surfaceWhite,
                            ),
                          ),
                          Text(
                            'Speak in Nepali or English',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.mintText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_isSpeaking)
                      IconButton(
                        tooltip: 'Stop Voice',
                        icon: const Icon(
                          Icons.stop_circle_outlined,
                          color: AppColors.incomeArrowBright,
                        ),
                        onPressed: _stopSpeaking,
                      ),
                    IconButton(
                      tooltip: 'Voice & Speech Settings',
                      icon: Icon(
                        _ttsEnabled
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        color: AppColors.surfaceWhite,
                      ),
                      onPressed: _openVoiceSettingsSheet,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.incomeArrowBright.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: const Icon(
                        Icons.smart_toy_rounded,
                        color: AppColors.incomeArrowBright,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Personal & Karobar AI • Preview before saving',
                        style: AppTypography.labelSmall.copyWith(
                          color: AppColors.mintText,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Voice / Permission Banner if active
          if (_voiceBannerError != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.alertBackground,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                border: Border.all(color: AppColors.alertBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.mic_off_rounded,
                    color: AppColors.expenseRed,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _voiceBannerError!,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.alertText,
                      ),
                    ),
                  ),
                  if (_micPermissionDenied && _micPermanentlyDenied)
                    TextButton(
                      onPressed: () => ref
                          .read(speechToTextServiceProvider)
                          .openSystemSettings(),
                      child: const Text('Settings'),
                    ),
                ],
              ),
            ),
          // Conversation & Suggested Prompts
          Expanded(
            child: ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                if (_messages.length <= 2) ...[
                  Text(
                    'Suggested Prompts',
                    style: AppTypography.labelSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _suggestedPrompts
                        .map(
                          (prompt) => ActionChip(
                            backgroundColor: AppColors.surfaceWhite,
                            side: const BorderSide(color: AppColors.mintBorder),
                            label: Text(
                              prompt,
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.forestGreen,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () => _sendMessage(prompt),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                ],
                ...List.generate(_messages.length, (idx) {
                  final msg = _messages[idx];
                  return _ChatMessageTile(
                    message: msg,
                    onReplay: () => _speakText(
                      msg.text,
                      isNepali: msg.isNepali,
                    ),
                    onConfirmDraft: msg.draft != null
                        ? () => _confirmDraft(idx, msg.draft!)
                        : null,
                    onEditDraft: msg.draft != null
                        ? () => _editDraftDialog(idx, msg.draft!)
                        : null,
                    onCancelDraft: msg.draft != null
                        ? () => _cancelDraft(idx, msg.draft!)
                        : null,
                    onSelectOption: msg.draft != null
                        ? (opt) => _resolveAmbiguity(idx, msg.draft!, opt)
                        : null,
                    onRetry: msg.errorText != null
                        ? () {
                            final prevUser = _messages
                                .sublist(0, idx)
                                .where((m) => m.isUser)
                                .lastOrNull;
                            if (prevUser != null) _sendMessage(prevUser.text);
                          }
                        : null,
                  );
                }),
                if (_isProcessing)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text('Hisab AI is analyzing...'),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // Editable Transcription Preview Bar (when speaking or reviewing speech)
          if (_hasTranscriptionPreview || _isListening)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.mintTint,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(color: AppColors.forestGreen, width: 1.2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _isListening ? Icons.graphic_eq_rounded : Icons.edit_note_rounded,
                        color: AppColors.forestGreen,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _isListening
                              ? 'Listening (${_languageMode.label}) • Level ${_soundLevel.toStringAsFixed(0)}'
                              : 'Review or Edit Transcription Before Sending',
                          style: AppTypography.titleSmall.copyWith(
                            color: AppColors.forestGreen,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _cancelListening,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _transcriptionCtrl,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Speak clearly or edit recognized text...',
                      fillColor: AppColors.surfaceWhite,
                      filled: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (_isListening)
                        FilledButton.tonalIcon(
                          onPressed: _toggleMicrophone,
                          icon: const Icon(Icons.stop_rounded),
                          label: const Text('Stop Mic'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: () => _sendMessage(_transcriptionCtrl.text),
                          icon: const Icon(Icons.send_rounded),
                          label: const Text('Process Command'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          // Language Mode Selector + Mic + Text Input Dock
          Container(
            padding: EdgeInsets.fromLTRB(
              14,
              10,
              14,
              MediaQuery.paddingOf(context).bottom + 12,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surfaceWhite,
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: AiLanguageMode.values.map((m) {
                      final selected = _languageMode == m;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(m.label),
                          selected: selected,
                          selectedColor: AppColors.forestGreen,
                          labelStyle: AppTypography.labelSmall.copyWith(
                            color: selected
                                ? AppColors.surfaceWhite
                                : AppColors.textPrimary,
                          ),
                          onSelected: (_) =>
                              setState(() => _languageMode = m),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    // Glowing Mic Button matching Reference
                    GestureDetector(
                      onTap: _toggleMicrophone,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _isListening
                              ? AppColors.expenseRed
                              : AppColors.forestGreen,
                          boxShadow: [
                            BoxShadow(
                              color: (_isListening
                                      ? AppColors.expenseRed
                                      : AppColors.forestGreen)
                                  .withValues(alpha: 0.35),
                              blurRadius: _isListening ? 14 : 8,
                            ),
                          ],
                        ),
                        child: Icon(
                          _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                          color: AppColors.surfaceWhite,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _textCtrl,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _sendMessage,
                        decoration: const InputDecoration(
                          hintText: 'Type or speak Nepali / English...',
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.forestGreen,
                        foregroundColor: AppColors.surfaceWhite,
                      ),
                      onPressed: () => _sendMessage(_textCtrl.text),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatMessageTile extends StatelessWidget {
  const _ChatMessageTile({
    required this.message,
    required this.onReplay,
    this.onConfirmDraft,
    this.onEditDraft,
    this.onCancelDraft,
    this.onSelectOption,
    this.onRetry,
  });

  final AiConversationMessage message;
  final VoidCallback onReplay;
  final VoidCallback? onConfirmDraft;
  final VoidCallback? onEditDraft;
  final VoidCallback? onCancelDraft;
  final void Function(AiAmbiguityOption option)? onSelectOption;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(
            color: AppColors.forestGreen,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Text(
            message.text,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.surfaceWhite,
            ),
          ),
        ),
      );
    }

    final draft = message.draft;
    final highlight = message.queryHighlight;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12, right: 24),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceWhite,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomRight: Radius.circular(18),
            bottomLeft: Radius.circular(4),
          ),
          border: Border.all(
            color: message.errorText != null
                ? AppColors.alertBorder
                : AppColors.borderLight,
          ),
          boxShadow: AppSpacing.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    message.text,
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Replay Response',
                  icon: const Icon(
                    Icons.volume_up_outlined,
                    size: 18,
                    color: AppColors.forestGreen,
                  ),
                  onPressed: onReplay,
                ),
              ],
            ),
            if (message.errorText != null && onRetry != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
              ),
            ],
            if (highlight != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.mintTint,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  border: Border.all(color: AppColors.mintBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(highlight.title, style: AppTypography.labelSmall),
                    const SizedBox(height: 2),
                    Text(
                      highlight.primaryMetric,
                      style: AppTypography.headlineMedium.copyWith(
                        color: AppColors.forestGreen,
                      ),
                    ),
                    Text(highlight.periodLabel, style: AppTypography.bodySmall),
                    if (highlight.details.isNotEmpty) ...[
                      const Divider(height: 14),
                      ...highlight.details.map(
                        (d) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  d.label,
                                  style: AppTypography.bodySmall,
                                ),
                              ),
                              Text(
                                d.value,
                                style: AppTypography.titleSmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (draft != null) ...[
              const SizedBox(height: 12),
              _DraftPreviewCard(
                draft: draft,
                onConfirm: onConfirmDraft,
                onEdit: onEditDraft,
                onCancel: onCancelDraft,
                onSelectOption: onSelectOption,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DraftPreviewCard extends StatelessWidget {
  const _DraftPreviewCard({
    required this.draft,
    this.onConfirm,
    this.onEdit,
    this.onCancel,
    this.onSelectOption,
  });

  final AiActionDraft draft;
  final VoidCallback? onConfirm;
  final VoidCallback? onEdit;
  final VoidCallback? onCancel;
  final void Function(AiAmbiguityOption option)? onSelectOption;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (draft.status) {
      AiDraftStatus.confirmed => AppColors.incomeGreen,
      AiDraftStatus.cancelled => AppColors.expenseRed,
      AiDraftStatus.superseded => AppColors.textMuted,
      AiDraftStatus.pendingConfirmation => AppColors.warningAmber,
    };
    final statusText = switch (draft.status) {
      AiDraftStatus.confirmed => 'Confirmed & Posted',
      AiDraftStatus.cancelled => 'Cancelled',
      AiDraftStatus.superseded => 'Updated',
      AiDraftStatus.pendingConfirmation => 'Preview • Confirmation Required',
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.scaffoldBackground,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              statusText,
              style: AppTypography.labelSmall.copyWith(color: statusColor),
            ),
          ),
          if (draft.entities.ambiguityOptions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: draft.entities.ambiguityOptions
                  .map(
                    (opt) => ActionChip(
                      label: Text(
                        opt.subtitle != null
                            ? '${opt.label} (${opt.subtitle})'
                            : opt.label,
                      ),
                      onPressed: draft.status == AiDraftStatus.pendingConfirmation
                          ? () => onSelectOption?.call(opt)
                          : null,
                    ),
                  )
                  .toList(),
            ),
          ] else ...[
            const SizedBox(height: 8),
            ...draft.previewRows.map(
              (r) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(r.label, style: AppTypography.bodySmall),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        r.value,
                        textAlign: TextAlign.right,
                        style: AppTypography.titleSmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (draft.entities.isDateUncertain &&
                draft.status == AiDraftStatus.pendingConfirmation) ...[
              const SizedBox(height: 6),
              Text(
                'Year was not stated on this Nepali date; please confirm or tap Edit to adjust.',
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.warningAmber,
                ),
              ),
            ],
            if (draft.validationError != null) ...[
              const SizedBox(height: 6),
              Text(
                draft.validationError!,
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.expenseRed,
                ),
              ),
            ],
            if (draft.status == AiDraftStatus.pendingConfirmation &&
                draft.entities.missingFields.isEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: draft.validationError == null ? onConfirm : null,
                      child: const Text('Confirm'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: onEdit,
                    child: const Text('Edit'),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: onCancel,
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: AppColors.expenseRed),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
