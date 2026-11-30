# Teams · Membership administration

Local web app that adds an existing user to a maintainable list of teams and channels. Requires Node.js 22 or newer, PowerShell 7 (`pwsh`), and the `Microsoft.Graph.Authentication` module. No npm packages need to be installed. You do not create your own app registration or configure a client ID or client secret.

## Features

- Sign in with Microsoft Graph using a one-time device code. No custom app registration is required.
- Keep a local list of teams and channels. Add entries from Microsoft, type them in, or import and export JSON.
- Look up team and channel names and fill in the Microsoft IDs and channel type.
- Search the organization's teams by typing part of the name when choosing a team to add to the list.
- Add several existing users and/or groups to many selected teams and channels in a single run, with progress while it works. Every user in a group (including nested groups) is added individually.
- Grant standard-channel access through team membership. Add private-channel members to the team first, then to the channel. Add shared-channel members directly.
- Skip a destination when the user is already a direct member. A failure in one destination does not stop the rest.
- Listen only on localhost. Graph tokens stay in the local PowerShell session and are not sent to the browser.

## Quick start

1. Copy or clone the project to a local folder on the computer, and start it from that folder. The app stores its list and runs PowerShell in the project folder.
2. Install Node.js 22 or newer and PowerShell 7.
3. Double-click `Start.cmd`.
4. Open http://localhost:3000 and choose **Sign in with Graph**.
5. Sign in with a work account that can manage the relevant memberships.
6. Get teams and channels, or import your own list. The list starts empty.
7. Enter the user's sign-in address, select the entries, and confirm.

## Setup

1. Copy or clone the project to a local folder on the computer, and start it from that folder. The app stores its list and runs PowerShell in the project folder.
2. Install PowerShell 7 if `pwsh` is not already available.
3. Double-click `Start.cmd`, or run `powershell -NoProfile -ExecutionPolicy Bypass -File .\Start.ps1` from the project folder. The start script finds Node.js and PowerShell 7 even when they are not on your PATH. It can use the Node.js runtime that comes with Codex. npm is not required. The app checks the Graph module automatically and installs it from the PowerShell Gallery for the current user if it is missing. The first installation needs internet access, but not administrator rights. An already installed module is reused without an automatic update. If installation or loading fails, an error is shown and startup stops. `npm start` can still be used if npm is installed.
4. Open http://localhost:3000 in the browser.
5. Click **Sign in with Graph**. The app shows a one-time code and a link to Microsoft sign-in. Open the link, enter the code, and sign in with a work account that can manage the relevant memberships. The app continues automatically when sign-in is complete.

The check lives in `ensure-graph.ps1` and also runs in the Graph process if the server is started directly with `node server.js`. The start script's dependencies can be checked without starting the server with `powershell -NoProfile -ExecutionPolicy Bypass -File .\Start.ps1 -CheckOnly`.

Sign-in uses Microsoft's existing Graph PowerShell application. The required delegated scopes are `User.Read`, `User.ReadBasic.All`, `Team.ReadBasic.All`, `Channel.ReadBasic.All`, `TeamMember.Read.All`, `TeamMember.ReadWriteNonOwnerRole.All`, `ChannelMember.ReadWrite.All`, and `GroupMember.Read.All` (to find groups and read their members). If you signed in before `GroupMember.Read.All` was added, sign out and sign in again. The organization may require administrator consent or block this Microsoft application.

The app asks Microsoft for a one-time device code, then passes that access token to the Graph module. Sign-in happens in the browser. That avoids the Web Account Manager error about a missing window handle in a background process. It also avoids a defect in current `Microsoft.Graph.Authentication` versions: `Connect-MgGraph -UseDeviceCode` can succeed, and the next Graph call then fails with `DeviceCodeCredential authentication failed: Object reference not set to an instance of an object.` The access token and its refresh token stay in the PowerShell process. The app refreshes the access token until you sign out. The organization's Conditional Access can block this sign-in method. See [Microsoft's sign-in documentation](https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/connect-mggraph?view=graph-powershell-1.0).

The previous `config.json` is no longer used.

## Use

The app starts with an empty access list and contains no organization-specific names or IDs. Sign in with your own organization's account and get teams and channels with **Get the organization's teams**, or add entries manually. You can also import your own JSON list. The files `teams-import.json` and `channels-import.json` are empty and can be used as a starting point.

- Get your teams and channels, or enter the team ID and channel ID manually. Names are display names only; Microsoft IDs identify the destination.
- Save, edit, or delete entries. The list is stored in `data/catalog.json` and can be exported and imported as JSON. Import replaces the list after confirmation.
- Use the search box above the team list to find a team quickly. Press Enter to pick the first match.
- Enter one or more users (UPN or Entra object ID) and/or groups (display name, email address, or group ID), separated by new lines, commas, or semicolons. Select entries and confirm the addition. For guests, use the object ID of a guest that already exists in the organization. A group name that matches several groups must be replaced by its ID or email address. Duplicate users are added once, and a run is limited to 300 users.
- Results are shown per entry. An existing direct membership is skipped. An error in one destination does not stop the rest. The result is not a transaction: successful additions remain if a later entry fails. Run again to retry the failed entries.

Standard channels follow team membership, which gives access to all of the team's standard channels. Private channels also require team membership; the app adds that first and tries again after a short synchronization delay. Shared channels are added directly without adding the user to the team. Indirect shared memberships and external B2B direct connect users are not handled separately. Microsoft can reject an addition depending on the account's permissions and the channel policy.

The app gets the organization's teams through Microsoft Graph /teams with Team.ReadBasic.All. IDs for other teams can be entered manually if the account has the required permissions. Each local browser session uses its own PowerShell process with a process-local Graph sign-in. Graph calls are made with `Invoke-MgGraphRequest`; tokens are not sent to the web app or the browser. The app refreshes the access token in that process. Sign out ends the session's PowerShell process and removes the app's sign-in, but does not sign the Windows account out of Microsoft.

The app listens only locally and is intended for one administrator on one computer. The list is shared by local browser sessions. It is not intended as a shared server on the network. Close the process with Ctrl+C after use.

## Check

`npm test` checks list validation, existing membership, and local HTTP access control. Live sign-in and membership must be checked in your tenant with your account.

Microsoft documentation: [Team membership](https://learn.microsoft.com/en-us/graph/api/team-post-members?view=graph-rest-1.0), [channel membership](https://learn.microsoft.com/en-us/graph/api/channel-post-members?view=graph-rest-1.0).
