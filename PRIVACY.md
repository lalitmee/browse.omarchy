# Privacy Policy — browse.omarchy Tab Bridge

**Effective date:** December 6, 2026

This privacy policy describes how the **browse.omarchy Tab Bridge** Chrome extension ("the Extension") handles user data.

## 1. Data Accessed

To fulfill its single purpose of bridging open browser tabs to the local `browse.omarchy` desktop launcher, the Extension accesses the following open tab metadata:

- Tab title
- Tab URL
- Favicon URL
- Tab ID, window ID, and active/focused state

The Extension does **not** read page contents, form inputs, passwords, cookies, browsing history outside currently open tabs, or any personally identifiable information.

## 2. How Data Is Used and Transmitted

- **Local-only communication:** Open tab metadata is sent exclusively over Chrome's `nativeMessaging` API to the local `browse.omarchy` native messaging host running on your own machine.
- **Tab switching:** When you select a tab in the `browse.omarchy` launcher, the local host instructs the Extension to activate and focus that tab and its browser window.
- **No remote servers:** The Extension does not make external network requests, does not transmit any data to remote servers, and does not include analytics, telemetry, or tracking scripts.

## 3. Permissions

- **`tabs`:** Required to read open tab titles, URLs, and favicons, and to activate/focus a user-selected tab.
- **`nativeMessaging`:** Required to communicate with the local `browse.omarchy` native messaging host on your machine.

## 4. Data Sharing and Limited Use

We do **not**:

- Sell or transfer user data to third parties.
- Use or transfer user data for purposes unrelated to the Extension's single purpose.
- Use or transfer user data to determine creditworthiness or for lending purposes.

## 5. Data Storage, Retention, and Deletion

The Extension itself does not persist user data to remote storage. Open tab snapshots are held only in local runtime state on your machine while the native messaging host is running. Uninstalling the Extension or removing the native messaging host immediately stops all tab metadata access.

## 6. Changes to This Policy

Updates to this privacy policy will be posted in this document with an updated effective date.

## 7. Contact

If you have questions about this privacy policy, please open an issue at:
https://github.com/lalitmee/browse.omarchy/issues
