import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backend/model_api.dart';
import 'backend/workbench.dart';
import 'language.dart';
import 'visuals.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.engine,
    required this.directory,
  });
  final LocalTutor engine;
  final Directory directory;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final base = TextEditingController(),
      model = TextEditingController(),
      keyInput = TextEditingController();
  ModelProfile saved = const ModelProfile();
  bool remote = false, busy = true, loaded = false;
  String? status, catalogMessage;
  ApiProvider provider = ApiProvider.openAI;
  String customBase = '', customModel = '';
  List<String> models = [];
  int catalogRevision = 0;
  bool listing = false, keyEdited = false;
  final keyFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    keyFocus.addListener(onKeyFocus);
    reload();
  }

  @override
  void dispose() {
    keyFocus.dispose();
    base.dispose();
    model.dispose();
    keyInput.dispose();
    super.dispose();
  }

  void display(ModelProfile p) {
    saved = p;
    widget.engine.profile = p;
    remote = p.enabled;
    invalidateCatalog();
    provider = ApiProvider.fromBase(p.base);
    customBase = provider == ApiProvider.custom ? p.base : '';
    customModel = provider == ApiProvider.custom ? p.model : '';
    base.text = p.base.isEmpty ? provider.base : p.base;
    model.text = p.model;
    keyInput.clear();
    loaded = true;
  }

  Future<void> reload() async {
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final p = await ModelProfile.read();
      if (mounted) setState(() => display(p));
    } on PlatformException {
      if (mounted) setState(() => status = tr.keychainFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted && loaded && remote) autoList();
  }

  void invalidateCatalog() {
    catalogRevision++;
    models = [];
    listing = false;
    keyEdited = false;
    catalogMessage = null;
  }

  void onKeyFocus() {
    if (!keyFocus.hasFocus && keyEdited && !busy && remote) {
      keyEdited = false;
      autoList();
    }
  }

  bool get needsCredential =>
      provider.needsKey &&
      keyInput.text.trim().isEmpty &&
      !(saved.hasKey && sameBase);

  void autoList() {
    if (base.text.trim().isNotEmpty && !needsCredential) {
      unawaited(fetchModels());
    }
  }

  void selectProvider(ApiProvider next) {
    if (next == provider) return;
    if (provider == ApiProvider.custom) {
      customBase = base.text;
      customModel = model.text;
    }
    setState(() {
      invalidateCatalog();
      provider = next;
      base.text = next == ApiProvider.custom ? customBase : next.base;
      model.text = sameBase
          ? saved.model
          : next == ApiProvider.custom
          ? customModel
          : '';
      keyInput.clear();
      status = null;
    });
    autoList();
  }

  Future<void> fetchModels() async {
    if (listing || busy || !remote || needsCredential) return;
    final revision = ++catalogRevision;
    setState(() {
      listing = true;
      keyEdited = false;
      catalogMessage = null;
    });
    try {
      final result = await ModelApi.listModels(
        base: base.text,
        newKey: keyInput.text.trim(),
      );
      if (!mounted || revision != catalogRevision) return;
      setState(() {
        models = result;
        if (result.isEmpty) catalogMessage = tr.modelListEmpty;
      });
    } on ApiFailure catch (e) {
      if (mounted && revision == catalogRevision) {
        setState(() {
          models = [];
          catalogMessage = e.message;
        });
      }
    } finally {
      if (mounted && revision == catalogRevision) {
        setState(() => listing = false);
      }
    }
  }

  bool get sameBase {
    try {
      return ModelProfile.normalizeBase(base.text) == saved.base;
    } on ApiFailure {
      return false;
    }
  }

  Future<void> run(Future<String?> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    FocusScope.of(context).unfocus();
    try {
      final message = await task();
      if (mounted) setState(() => status = message);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => status = e.message);
    } on PlatformException {
      if (mounted) setState(() => status = tr.keychainFailed);
    } on FileSystemException {
      if (mounted) setState(() => status = tr.storageFailed);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit({required bool probe}) => run(() async {
    final endpoint = remote
        ? ModelProfile.normalizeBase(base.text)
        : saved.base;
    final id = model.text.trim();
    final token = keyInput.text.trim();
    if (remote && id.isEmpty) throw ApiFailure(tr.modelRequired);
    if (token.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw ApiFailure(tr.invalidKey);
    }
    if (probe) {
      await ModelApi.complete(
        base: endpoint,
        model: id,
        newKey: token,
        messages: const [
          {'role': 'user', 'content': 'Reply OK.'},
        ],
      );
      return tr.probeSuccess;
    }
    final p = await ModelProfile.save(
      enabled: remote,
      base: endpoint,
      model: id,
      newKey: token,
    );
    widget.engine.profile = p;
    if (mounted) {
      if (remote) {
        saved = p;
        keyInput.clear();
        keyEdited = false;
      } else {
        display(p);
      }
    }
    return tr.settingsSaved;
  });

  Future<void> forget() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr.forgetProfile),
        content: Text(tr.forgetDetail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr.forgetProfile),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      await ModelProfile.forget();
      widget.engine.profile = const ModelProfile();
      if (mounted) display(const ModelProfile());
      return tr.settingsSaved;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: Text(tr.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(28, 12, 28, 30),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 660),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr.interfaceLanguage, style: heading(22)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: DropdownButton<String>(
                      value: language.value.languageCode,
                      items: const [
                        DropdownMenuItem(value: 'zh', child: Text('简体中文')),
                        DropdownMenuItem(value: 'en', child: Text('English')),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => run(() async {
                              if (v != null) {
                                await changeLanguage(
                                  widget.directory,
                                  Locale(v),
                                );
                                await widget.engine.initialize();
                              }
                              return null;
                            }),
                    ),
                  ),
                  const Divider(height: 32),
                  Text(tr.tutorProvider, style: heading(22)),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(value: false, label: Text(tr.onDevice)),
                        ButtonSegment(value: true, label: Text(tr.modelApi)),
                      ],
                      selected: {remote},
                      onSelectionChanged: busy || !loaded
                          ? null
                          : (v) {
                              setState(() {
                                invalidateCatalog();
                                remote = v.single;
                                status = null;
                              });
                              if (remote) autoList();
                            },
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!remote)
                    Text(
                      widget.engine.installed
                          ? tr.systemModel
                          : tr.offlineLookup,
                    ),
                  if (remote) ...[
                    Text(tr.apiScope),
                    const SizedBox(height: 16),
                    InputDecorator(
                      decoration: InputDecoration(
                        labelText: tr.provider,
                        border: const OutlineInputBorder(),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<ApiProvider>(
                          value: provider,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            for (final p in ApiProvider.values)
                              DropdownMenuItem(
                                value: p,
                                child: Text(switch (p) {
                                  ApiProvider.openAI => 'OpenAI',
                                  ApiProvider.deepSeek => 'DeepSeek',
                                  ApiProvider.ollama => tr.localOllama,
                                  ApiProvider.custom => tr.customProvider,
                                }),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (p) {
                                  if (p != null) selectProvider(p);
                                },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: base,
                      enabled: !busy,
                      readOnly: provider != ApiProvider.custom,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: tr.apiBase,
                        hintText: 'https://example.com/v1',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {
                        invalidateCatalog();
                        keyInput.clear();
                        model.clear();
                        status = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: keyInput,
                      focusNode: keyFocus,
                      enabled: !busy,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: tr.apiKey,
                        helperText: saved.hasKey && sameBase
                            ? tr.savedKey
                            : tr.optionalKey,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {
                        invalidateCatalog();
                        keyEdited = true;
                        status = null;
                      }),
                      onSubmitted: (_) {
                        keyEdited = false;
                        autoList();
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: tr.availableModels,
                              border: const OutlineInputBorder(),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                isExpanded: true,
                                isDense: true,
                                menuMaxHeight: 340,
                                value: models.contains(model.text)
                                    ? model.text
                                    : null,
                                hint: Text(
                                  listing ? tr.loadingModels : tr.selectModel,
                                ),
                                items: [
                                  for (final id in models)
                                    DropdownMenuItem(
                                      value: id,
                                      child: Text(
                                        id,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: busy || models.isEmpty
                                    ? null
                                    : (id) {
                                        if (id != null) {
                                          setState(() {
                                            model.text = id;
                                            status = null;
                                          });
                                        }
                                      },
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr.refreshModels,
                          icon: const Icon(Icons.refresh),
                          onPressed:
                              busy ||
                                  listing ||
                                  needsCredential ||
                                  base.text.trim().isEmpty
                              ? null
                              : fetchModels,
                        ),
                      ],
                    ),
                    if (needsCredential || catalogMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          needsCredential ? tr.keyForList : catalogMessage!,
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: model,
                      enabled: !busy,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: tr.modelId,
                        helperText: tr.manualModel,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() => status = null),
                    ),
                    const SizedBox(height: 12),
                    Text(tr.probeDetail, style: const TextStyle(color: muted)),
                  ],
                  const SizedBox(height: 16),
                  if (busy) const LinearProgressIndicator(minHeight: 2),
                  if (status != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        status!,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (loaded)
                        FilledButton(
                          onPressed: busy ? null : () => submit(probe: false),
                          child: Text(tr.saveSettings),
                        )
                      else
                        TextButton(
                          onPressed: busy ? null : reload,
                          child: Text(tr.retry),
                        ),
                      if (remote && loaded)
                        OutlinedButton(
                          onPressed: busy ? null : () => submit(probe: true),
                          child: Text(tr.testConnection),
                        ),
                      if (saved.base.isNotEmpty)
                        TextButton(
                          onPressed: busy ? null : forget,
                          child: Text(tr.forgetProfile),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
