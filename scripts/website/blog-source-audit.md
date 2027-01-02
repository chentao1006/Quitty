# Blog source audit

2027-01-01 / give-yourself-a-few-seconds — public v1.1.28. `Quitty/SettingsViewController.swift` (quit delay slider, 0...60), `Quitty/Settings.swift` (`quitDelaySeconds`, default 10), `Quitty/WindowWatcher.swift` (window-created generation cancellation, final two zero-window checks, eligibility recheck and terminate), `Quitty/AppDelegate.swift` (Recently Quit, Reopen, menu bar visibility), EN and zh-Hans `Localizable.strings` (exact labels). Article distinguishes quit delay from guaranteed termination and reopen from restoration; illustration is not real UI. No fabricated user testing or performance claims.

Add future articles to `blog-posts.json`, then run `python3 scripts/website/build-blog.py` and `python3 scripts/website/test-site.py`.


2027-01-02 / start-with-only-listed-apps — public v1.1.28. Settings.swift shouldQuitApp/isPotentiallyRelevant/shouldProtectApp; SettingsViewController.swift appListContent, plusButton, addApp; zh-Hans/en Localizable.strings exact mode_include/mode_exclude labels. WindowWatcher final safety checks remain. No personal usage or measurement claims; schematic not screenshot.
