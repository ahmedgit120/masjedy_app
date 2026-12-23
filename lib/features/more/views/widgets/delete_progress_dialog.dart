import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Blocking progress dialog shown while delete-my-data wipes the
/// device. It must not be dismissible by ANY route: barrier tap
/// (barrierDismissible: false at the show site), Android back
/// button / predictive-back gesture, or iOS swipe — dismissing it
/// mid-wipe would unblock the UI while cubits are reset and prefs
/// are being cleared, letting taps write data back. [PopScope]
/// with canPop: false covers the system back paths that
/// barrierDismissible does not.
class DeleteProgressDialog extends StatelessWidget {
  const DeleteProgressDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text('delete_my_data'.tr())),
          ],
        ),
      ),
    );
  }
}
