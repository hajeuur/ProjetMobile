# 07: Admin
- Same login screen; `role = admin` opens the admin area.
- Seed the first admin from `env.json`, never a hardcoded password.
- List and search users; disable or re-enable access; delete a user and their household data; "revoke all sessions".
- Confirmation dialog for destructive actions. The admin cannot delete or disable the last admin.
- Check the role in the service layer, not only by hiding buttons.
Done when: tests prove a normal user cannot call admin actions.
