import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/vault_settings.dart';
import '../theme.dart';
import 'mac_controls.dart';
import 'section_card.dart';

/// 普通参数 + 高级参数的共用编辑器；onboarding 与设置页使用同一份校验逻辑。
class VaultSettingsForm extends StatefulWidget {
  const VaultSettingsForm({
    required this.initial,
    required this.onChanged,
    this.title = '普通参数',
    this.enabled = true,
    this.showAdvanced = true,
    super.key,
  });

  final VaultSettings initial;
  final String title;
  final ValueChanged<VaultSettings> onChanged;
  final bool enabled;
  final bool showAdvanced;

  @override
  State<VaultSettingsForm> createState() => VaultSettingsFormState();
}

class VaultSettingsFormState extends State<VaultSettingsForm> {
  late final TextEditingController _session;
  late final TextEditingController _pack;
  late final TextEditingController _slice;
  late final TextEditingController _small;
  late final TextEditingController _minCompress;
  late final TextEditingController _sparse;
  late final TextEditingController _staging;
  late final TextEditingController _exclude;

  late int _zstd;
  late String _scanMode;
  late String _hardlinks;
  late String _onChange;
  late bool _ignoreXattr;
  String? _error;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _session = TextEditingController();
    _pack = TextEditingController();
    _slice = TextEditingController();
    _small = TextEditingController();
    _minCompress = TextEditingController();
    _sparse = TextEditingController();
    _staging = TextEditingController();
    _exclude = TextEditingController();
    for (final controller in [
      _session,
      _pack,
      _slice,
      _small,
      _minCompress,
      _sparse,
      _staging,
      _exclude,
    ]) {
      controller.addListener(_emit);
    }
    _apply(widget.initial);
  }

  void _apply(VaultSettings settings) {
    _applying = true;
    _session.text = '${settings.sessionMaxMib}';
    _pack.text = '${settings.packMaxMiB}';
    _slice.text = '${settings.slicePlainMiB}';
    _small.text = '${settings.smallFileMiB}';
    _minCompress.text = '${settings.minCompressKiB}';
    _sparse.text = '${settings.sparseMaxMiB}';
    _staging.text = settings.stagingDir;
    _exclude.text = settings.excludeRules.join('\n');
    _zstd = settings.zstdLevel;
    _scanMode = settings.scanMode;
    _hardlinks = settings.followHardlinks;
    _onChange = settings.onChangeStrategy;
    _ignoreXattr = settings.ignoreXattr;
    _error = null;
    _applying = false;
  }

  @override
  void dispose() {
    for (final controller in [
      _session,
      _pack,
      _slice,
      _small,
      _minCompress,
      _sparse,
      _staging,
      _exclude,
    ]) {
      controller
        ..removeListener(_emit)
        ..dispose();
    }
    super.dispose();
  }

  int _parse(TextEditingController controller) {
    return int.tryParse(controller.text.trim()) ?? -1;
  }

  VaultSettings read() {
    return VaultSettings(
      packMaxMiB: _parse(_pack),
      slicePlainMiB: _parse(_slice),
      smallFileMiB: _parse(_small),
      sessionMaxMib: _parse(_session),
      zstdLevel: _zstd,
      minCompressKiB: _parse(_minCompress),
      scanMode: _scanMode,
      excludeRules: List<String>.unmodifiable(
        _exclude.text
            .split('\n')
            .map((rule) => rule.trim())
            .where((rule) => rule.isNotEmpty),
      ),
      followHardlinks: _hardlinks,
      ignoreXattr: _ignoreXattr,
      sparseMaxMiB: _parse(_sparse),
      onChangeStrategy: _onChange,
      stagingDir: _staging.text.trim(),
    );
  }

  String? validate() {
    final error = read().validate();
    if (mounted) setState(() => _error = error);
    return error;
  }

  void resetToDefaults() {
    _apply(const VaultSettings());
    setState(() {});
    _emit();
  }

  void _emit() {
    if (_applying) return;
    widget.onChanged(read());
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _pickStaging() async {
    final path = await getDirectoryPath(confirmButtonText: '选择暂存目录');
    if (path == null || !mounted) return;
    _staging.text = path;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            TextButton(
              onPressed: widget.enabled ? resetToDefaults : null,
              child: const Text('恢复推荐值'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns = constraints.maxWidth >= 620;
            final session = _NumberField(
              controller: _session,
              enabled: widget.enabled,
              label: '单次备份上限',
              suffix: 'MiB',
              helper: '默认 50 GiB。达到上限时，本次提交会截断。',
            );
            final compression = _SliderField(
              label: '压缩级别',
              value: _zstd,
              enabled: widget.enabled,
              onChanged: (value) {
                setState(() => _zstd = value);
                _emit();
              },
            );
            if (!twoColumns) {
              return Column(
                children: [session, const SizedBox(height: 14), compression],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: session),
                const SizedBox(width: 24),
                Expanded(child: compression),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        const Divider(),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('扫描模式', style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 3),
                  Text(
                    _scanMode == 'strict'
                        ? '逐个读取文件并计算哈希，耗时较长。'
                        : '根据修改时间和文件大小判断变化。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            MacSegmentedControl<String>(
              value: _scanMode,
              enabled: widget.enabled,
              items: const [
                MacSegmentedItem(value: 'fast', label: '快速'),
                MacSegmentedItem(value: 'strict', label: '严格'),
              ],
              onChanged: (next) {
                setState(() => _scanMode = next);
                _emit();
              },
            ),
          ],
        ),
        const SizedBox(height: 22),
        TextField(
          controller: _exclude,
          enabled: widget.enabled,
          minLines: 3,
          maxLines: 6,
          style: const TextStyle(
            fontFamily: 'Menlo',
            fontFamilyFallback: ['Consolas', 'Courier New'],
            fontSize: 12,
            height: 1.5,
          ),
          decoration: const InputDecoration(
            labelText: '排除规则（每行一条 glob，相对源目录）',
            hintText: '*.tmp\nnode_modules/**\n.DS_Store',
            helperText: '留空时备份所有文件。以 # 开头的行也会作为规则生效。',
            helperMaxLines: 2,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          NoticeBanner(
            title: '参数不合法',
            message: _error!,
            color: AppColors.danger,
            icon: CupertinoIcons.exclamationmark_circle,
          ),
        ],
        if (widget.showAdvanced) ...[
          const SizedBox(height: 18),
          const Divider(),
          ExpansionTile(
            minTileHeight: 46,
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: EdgeInsets.zero,
            iconColor: AppColors.muted,
            collapsedIconColor: AppColors.muted,
            title: Text('高级参数', style: Theme.of(context).textTheme.labelLarge),
            children: _buildAdvanced(context),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildAdvanced(BuildContext context) {
    return [
      NoticeBanner(
        title: '存储设置只影响后续备份',
        message: '已有快照仍可读取。调小 pack 后，每次同步或重传的数据更少，但文件数量会增加。',
        color: AppColors.muted,
        icon: CupertinoIcons.info,
      ),
      const SizedBox(height: 20),
      LayoutBuilder(
        builder: (context, constraints) {
          const gap = 16.0;
          final columns = constraints.maxWidth >= 660
              ? 3
              : constraints.maxWidth >= 440
              ? 2
              : 1;
          final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
          final fields = [
            _NumberField(
              controller: _pack,
              enabled: widget.enabled,
              label: 'pack 上限',
              suffix: 'MiB',
              helper: '单个 pack 文件的最大容量',
            ),
            _NumberField(
              controller: _slice,
              enabled: widget.enabled,
              label: 'slice 上限',
              suffix: 'MiB',
              helper: '1–64 MiB，决定随机读取粒度',
            ),
            _NumberField(
              controller: _small,
              enabled: widget.enabled,
              label: '小文件阈值',
              suffix: 'MiB',
              helper: '小于或等于此值时整文件打包',
            ),
            _NumberField(
              controller: _minCompress,
              enabled: widget.enabled,
              label: '最小压缩阈值',
              suffix: 'KiB',
              helper: '0–1024 KiB，小于此值时不压缩',
            ),
            _NumberField(
              controller: _sparse,
              enabled: widget.enabled,
              label: '稀疏文件上限',
              suffix: 'MiB',
              helper: '设为 0 时遇到稀疏文件即报错',
            ),
          ];
          return Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: gap,
              runSpacing: 18,
              children: [
                for (final field in fields)
                  SizedBox(width: width, child: field),
              ],
            ),
          );
        },
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'slice 上限和小文件阈值均须比 pack 上限至少小 50 字节。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _staging,
              enabled: widget.enabled,
              style: const TextStyle(
                fontFamily: 'Menlo',
                fontFamilyFallback: ['Consolas', 'Courier New'],
                fontSize: 12,
              ),
              decoration: const InputDecoration(
                labelText: '暂存目录（可选）',
                hintText: '默认使用 <TargetDir>.tmp',
                helperText: '必须与备份目录位于同一卷，且在同步范围外。',
                helperMaxLines: 2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: widget.enabled ? _pickStaging : null,
            child: const Text('选择…'),
          ),
        ],
      ),
      const SizedBox(height: 14),
      MacSwitchRow(
        value: _ignoreXattr,
        onChanged: widget.enabled
            ? (value) {
                setState(() => _ignoreXattr = value);
                _emit();
              }
            : null,
        title: Text(
          '忽略 xattr / ACL',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        subtitle: Text(
          '扩展属性和 ACL 无法还原。关闭此选项后，检测到扩展属性时会停止备份（E21）。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final two = constraints.maxWidth >= 620;
          final hardlinks = DropdownButtonFormField<String>(
            key: ValueKey('hardlinks-$_hardlinks'),
            initialValue: _hardlinks,
            icon: const Icon(CupertinoIcons.chevron_up_chevron_down, size: 14),
            style: Theme.of(context).textTheme.bodyLarge,
            decoration: const InputDecoration(
              labelText: '硬链接',
              helperText: '拆分备份会丢失硬链接关系。',
            ),
            items: const [
              DropdownMenuItem(value: 'error', child: Text('报错')),
              DropdownMenuItem(value: 'split', child: Text('拆分备份')),
            ],
            onChanged: widget.enabled
                ? (value) {
                    setState(() => _hardlinks = value ?? 'error');
                    _emit();
                  }
                : null,
          );
          final onChange = DropdownButtonFormField<String>(
            key: ValueKey('onchange-$_onChange'),
            initialValue: _onChange,
            icon: const Icon(CupertinoIcons.chevron_up_chevron_down, size: 14),
            style: Theme.of(context).textTheme.bodyLarge,
            decoration: const InputDecoration(labelText: '读取中源文件变化'),
            items: const [
              DropdownMenuItem(value: 'retry', child: Text('重试')),
              DropdownMenuItem(value: 'skip', child: Text('跳过并报告')),
              DropdownMenuItem(value: 'fail', child: Text('整次失败')),
            ],
            onChanged: widget.enabled
                ? (value) {
                    setState(() => _onChange = value ?? 'retry');
                    _emit();
                  }
                : null,
          );
          if (!two) {
            return Column(
              children: [hardlinks, const SizedBox(height: 12), onChange],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: hardlinks),
              const SizedBox(width: 12),
              Expanded(child: onChange),
            ],
          );
        },
      ),
    ];
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.enabled,
    required this.label,
    required this.suffix,
    required this.helper,
  });

  final TextEditingController controller;
  final bool enabled;
  final String label;
  final String suffix;
  final String helper;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.number,
      style: Theme.of(context).textTheme.bodyLarge,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        helperText: helper,
        helperMaxLines: 2,
      ),
    );
  }
}

class _SliderField extends StatelessWidget {
  const _SliderField({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final int value;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const Spacer(),
            Text('zstd $value', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        Slider(
          value: value.toDouble(),
          min: 1,
          max: 22,
          divisions: 21,
          label: '$value',
          onChanged: enabled ? (next) => onChanged(next.round()) : null,
        ),
        Text(
          '1 最快　5 均衡　19 适合长期归档',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
