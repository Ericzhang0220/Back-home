# App Review Information — Notes (Guideline 2.1)

Paste the section below into App Store Connect → App Review Information → Notes, and attach `back_home_review_walkthrough.mp4` (also uploadable as a screen recording in the Resolution Center reply).

---

**Screen recording**
The attached recording starts at app launch and shows, in order:
1. Registration: Create → phone number → verification code → display name → daily mood check-in.
2. The home room (3D room, rest mode) and the main tabs.
3. User-generated content in the Hall: ⋯ on another user's post → Report → reason → confirmation; then ⋯ → Block → confirm, and the blocked user's post disappears.
4. AI companion chat (Chat → AI): sending a message and receiving a reply.
5. Human chat discovery (Chat → Human): ⋯ on a person's card offers Report profile and Block.
6. Log out (Profile → gear → Log out), then logging back in with the same account.
7. Account deletion (Profile → gear → Delete account → type DELETE → Delete forever), which returns to the sign-in screen.

**1. Purpose and audience**
Back Home is a calm self-care app for anyone who wants a gentle daily routine. Each day the user checks in with their mood. They can decorate a cozy 3D room, talk with AI companion characters, and share short posts in a supportive community feed called the Hall. Its purpose is low-pressure daily reflection and gentle social connection.

**2. Setup and test credentials**
No special setup is needed. Every feature is available right after sign-up.
- Sign in with phone: tap **Sign in** (or **Create**), keep the phone method selected, and enter **+1 650-555-1234**.
- Tap **Send code**, then enter the verification code **123456**. This is a Firebase test number, so no SMS is sent.
- If the account was deleted during an earlier review, choose **Create** with the same number to make a fresh account.
- Sign in with Apple and email sign-in are also available.

**3. External services**
- **Firebase (Google):** authentication, database, file storage and server functions.
- **OpenAI API:** generates the AI companion chat replies. It also pre-moderates Hall posts and comments before they are published.
- **Open-Meteo** and the **US Naval Observatory API:** weather and moon phase for the room's window scene. These receive only approximate coordinates (rounded), and only if the user allows location; no account data is sent.
- **Apple MusicKit:** optional background music.
- **Sign in with Apple.** When an account is deleted, its Apple token is revoked.

**4. Paid content**
The app has no in-app purchases, subscriptions or other paid content. The "Likes" shown in the room shop are earned in-app through activity. They cannot be bought and have no real-money value.

**5. User-generated content safeguards**
- Hall posts and comments are automatically screened before they are published.
- Every post, comment, user profile and chat has a ⋯ menu with **Report** (with a reason) and **Block**.
- Blocking immediately hides that user's posts, comments and messages from the blocker.
- Reports and blocks go to our moderation queue. We review them within 24 hours and remove offending content or users.

**6. Regional differences**
The app works the same in all regions.

**7. Regulated material**
The app does not include any regulated content, such as medical, financial, gambling, or alcohol/tobacco material. The mood check-ins are for personal reflection only and are not medical advice.
