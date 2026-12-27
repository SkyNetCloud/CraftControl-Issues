# CraftControl Changelog

## December 27, 2026 - Maintenance and module retries

- The public homepage displays a maintenance status during planned maintenance.
- ComputerCraft modules show maintenance status and retry when the service returns. Local reactor safety checks continue during maintenance.

## December 26, 2026 - Dashboard and account release

- Added a collapsible sidebar with CraftControl icons and simplified Workspace settings.
- Improved Security pages for linked logins and profile photos.
- Added email verification and password recovery using Resend. Administrators can resend verification emails to unverified accounts.
- Added optional Discord integration for private status, energy, fluid, reactor, and player reports. Server administrators can configure scheduled channel alerts.
- Added clean page URLs such as `/signin` and `/dashboard/home`. Existing `.php` links continue to work.
- Reduced dashboard refresh data and deferred loading guide images until needed.
- Improved security confirmations, rate limiting, and protection of internal files.

## December 24, 2026 - Monitoring and setup updates

- Refreshed the homepage, sign-in, sign-up, and two-factor screens.
- Updated Overview with status filters, computer health, recent contact, and module shortcuts. Added computer diagnostics for connection and peripheral health.
- Added member invitations with per-module viewing and control permissions. Owners can change or revoke access.
- Added profile photos and optional History graphs for energy, fluid, player activity, and reactors. History is off by default and can be enabled in Workspace settings.
- Expanded Energy and Fluid Monitor readings to include stored amounts, capacity, and input and output rates. Estimated rates are labeled.
- Added actual and configured Mekanism burn rates to Reactor Control.
- Improved the installer and module updates, including ComputerCraft on Minecraft 1.7.10 without wget.
- Added setup guides for Minecraft 1.7.10 and 1.21.1 with mod requirements, installation steps, and screenshots. Older computers can have their Minecraft version identified manually.
- Improved player tracking retries and inventory reporting, and refreshed module guide screenshots.
- Clarified legacy reactor compatibility. Big Reactors 0.4.3A was verified on 1.7.10, while the tested Mekanism CE fission port did not expose CraftControl reactor controls.
