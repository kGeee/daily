# Secrets (local only)

Put a shared Anthropic key for TestFlight testers in `TesterKey.txt` here, just the key on one line
(`sk-ant-...`). The file is gitignored. Xcode bundles it automatically (synchronized folder), and the
app uses it only when a tester hasn't added their own key in Settings → AI.

Use a key from a dedicated Console workspace (e.g. "Daily testers") with a monthly spend limit, so
a leaked key can only cost that much. Rotate it by replacing the file and shipping a new build.
