import 'package:flutter/material.dart';

import '../themes/app_colors.dart';
import '../helpers/material_opener.dart';

/// Material card for data stored in SQLite (localData technique).
///
/// How the file is opened (original/optimised, streamed/cached)
/// is decided by MaterialOpener from the optimisedMedia and
/// offlineCache techniques. With offlineCache on, a small icon
/// shows whether the material is already available offline.
class MaterialCardSqlite extends StatefulWidget {

  final Map<String, dynamic> material;
  final bool darkTheme;

  const MaterialCardSqlite({
    super.key,
    required this.material,
    required this.darkTheme,
  });

  @override
  State<MaterialCardSqlite> createState() => _MaterialCardSqliteState();
}

class _MaterialCardSqliteState extends State<MaterialCardSqlite> {

  String? _localPath;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    _checkCache();
  }

  @override
  void didUpdateWidget(covariant MaterialCardSqlite oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.material['local_path'] != widget.material['local_path']) {
      _checkCache();
    }
  }

  Future<void> _checkCache() async {
    final path = await MaterialOpener.cachedPath(widget.material);
    if (!mounted) return;
    setState(() {
      _localPath = path;
    });
  }

  Future<void> _open() async {
    if (_downloading) return;

    await MaterialOpener.open(
      context,
      widget.material,
      onBusy: (busy) {
        if (!mounted) return;
        setState(() {
          _downloading = busy;
        });
      },
    );

    // The file may have been downloaded just now
    await _checkCache();
  }

  @override
  Widget build(BuildContext context) {

    IconData icon = Icons.description;

    final fileType = (widget.material['type'] ?? '')
        .toString()
        .toLowerCase();

    if (fileType.contains('pdf')) {
      icon = Icons.picture_as_pdf;
    }
    else if (fileType.contains('mp4') ||
        fileType.contains('video')) {
      icon = Icons.video_library;
    }
    else if (fileType.contains('jpg') ||
        fileType.contains('jpeg') ||
        fileType.contains('png') ||
        fileType.contains('image')) {
      icon = Icons.image;
    }
    else if (fileType.contains('doc') ||
        fileType.contains('docx') ||
        fileType.contains('word')) {
      icon = Icons.article;
    }

    return Container(
      margin: const EdgeInsets.only(
        bottom: 10,
      ),

      decoration: BoxDecoration(
        color: AppColors.card(widget.darkTheme,),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: AppColors.border(widget.darkTheme,),
        ),
        boxShadow: widget.darkTheme
            ? []
            : [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),

      child: ListTile(leading:
      Icon(
        icon,
        color: AppColors.primary,
      ),

          title: Text(
            widget.material['title'],
            style: TextStyle(
              color: AppColors.text(widget.darkTheme,),
            ),
          ),

        trailing: _downloading
            ? const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
            : Icon(
          _localPath != null
              ? Icons.offline_pin
              : Icons.cloud_download_outlined,
          color: _localPath != null
              ? AppColors.primary
              : AppColors.subText(widget.darkTheme),
          size: 20,
        ),

        onTap: _open,
      ),
    );
  }
}
