# Vega — For You. For Yours.

**A Hybrid AI iOS Assistant Built with SwiftUI, Apple Foundation Models, and Firebase AI Logic**

> *Private on-device intelligence when it's just for you. Multimodal Cloud Gemini and real-time Firestore when it brings your family closer.*

---

## Overview

Most AI assistants are built for a single user in isolation, even though families living across cities and timezones constantly worry about each other's daily routines, meals, and medication adherence.

**Vega** bridges personal productivity and family care through a dual-lens hybrid architecture:
1. **For You (On-Device Private AI):** Everyday chats, voice transcripts, and medication schedule extraction run locally on iPhone via **Apple Foundation Models**, keeping personal thoughts fast, offline-capable, and private.
2. **For Yours (Shared Cloud Gemini & Real-Time Firestore):** When family connection or multimodal vision is needed, Vega routes through **Firebase AI Logic** (`FirebaseAI`), **Firebase Remote Config**, and **Cloud Firestore** to power real-time safety escalations, live timezone presence, nutritional meal analysis, and multilingual family chat.

---

## Hybrid AI Architecture

    +-------------------------------------------------------------------------+
    |                          VEGA iOS APP (SwiftUI)                         |
    +-----------------------------------+-------------------------------------+
    |        FOR YOU (On-Device)        |         FOR YOURS (Cloud)           |
    |  - Apple Foundation Models        |  - Firebase AI Logic (Gemini)       |
    |  - Local Chat-to-Care NLP Parser  |  - Cloud Gemini Vision (Meal Scan)  |
    |  - On-Device Speech Recognition   |  - Firebase Remote Config Routing   |
    |  - PCM Looping Alarm Synthesizer  |  - Cloud Firestore Real-Time Sync   |
    |  - Isolated Personal Sessions     |  - Firebase Auth & App Check        |
    +-----------------------------------+-------------------------------------+

### How Firebase AI Logic Is Used at Runtime
* **Dynamic Hybrid Policy (`FirebaseRemoteConfig`):** Fetches live routing policies (`auto`, `prefer_on_device`, `prefer_in_cloud`) at runtime so inference routing can be tuned without an app update.
* **Cloud Gemini Multimodal & Text (`FirebaseAI`):**
  * **Cloud Gemini Vision:** Analyzes live-camera meal check-in photos into structured JSON containing calories, protein, carbs, healthy fats, key vitamins, and personalized nutrition tips.
  * **Group Concierge (`@Vega`):** Responds inside shared family and private 1-on-1 rooms while keeping personal chat history strictly isolated.
  * **Multilingual Generation Bridge:** Translates family messages in one tap between **English**, **Gujarati**, and **Hindi**.
  * **Birthday Specials & Weekly Family Digest:** Synthesizes shared family meal logs, protein balance, and photo memories into actionable celebration ideas and weekly summaries.

---

## Key Features

### 1. Hybrid Chat (`Chat` Tab)
* **Live Mode Switcher:** Switch between **Auto**, **On-Device**, and **Cloud** routing at any time, with transparent engine badges on every response.
* **Chat-to-Care Sync:** Mentioning a reminder in natural language (e.g., *"Remind me to take Vitamin D at 9 PM"*) extracts the schedule and adds an alarm directly to the Care tab.
* **On-Device Voice Input:** Dictate messages hands-free with on-device speech recognition.

### 2. Care Alarms & 3rd-Miss Family Escalation (`Care` Tab)
* **Daily Adherence Ring:** Tracks completed vs. upcoming daily medication doses.
* **Global Full-Screen Looping Alarm:** Fires over any active tab using a synthesized PCM audio loop so critical doses aren't missed like silent banners.
* **3-Strike Firestore Escalation:** Dismissing an alarm 3 times dispatches an urgent alert to `urgent_alarms` in Firestore, ringing an emergency check-in overlay on a trusted family member's iPhone with one-tap **Call** and **SMS** actions.

### 3. Family Connection Hub (`Family` Tab)
* **Directional Relationship Labels:** Users connect via Gmail or phone invites and label who each contact is *to them* (Mother, Father, Sister, Partner, Friend) without forcing a single global role.
* **Room Isolation:** Family Group Chats stay separate from Private 1-on-1 rooms, and both stay isolated from personal AI chats.
* **Live Abroad Timezone Strip:** Displays each loved one's real-time local clock, day/night indicator, and daily meal progress ring.
* **Strict Live-Camera Meal Check-Ins:** Optional camera-only verification mode for family members living abroad, scored by Cloud Gemini Vision with macro gauge bars and vitamin chips.
* **Reached Safely & Birthday Recaps:** One-tap safety check-in pulses, Weekly Family Digests, and automatic photo collages for upcoming birthdays.

---

## Tech Stack

* **UI & Platform:** Swift 5, SwiftUI, PhotosUI, AVFoundation, Speech (iOS 26+)
* **On-Device AI:** Apple `FoundationModels` framework (`SystemLanguageModel`)
* **Cloud AI & Backend:** Firebase AI Logic (`FirebaseAI`), Firebase Remote Config, Cloud Firestore, Firebase Authentication, Firebase App Check

---

## Local Setup & Running in Xcode

1. **Clone the repository:**

       git clone https://github.com/Nivpatel-22/Vega-HybridAI.git
       cd Vega-HybridAI

2. **Open in Xcode:**
   Open the `.xcodeproj` in Xcode 16 / Xcode 26+.
3. **Add Firebase Configuration:**
   * Create a project in the [Firebase Console](https://console.firebase.google.com/) and enable **Firebase AI Logic**, **Authentication** (Google & Phone), **Cloud Firestore**, **Remote Config**, and **App Check**.
   * Download your `GoogleService-Info.plist` and drag it into the app target in Xcode *(excluded from Git via `.gitignore` for security)*.
   * For local debug builds, register your Xcode debug token in **Firebase Console -> App Check**.
4. **Configure Remote Config (Optional):**
   Add a string parameter named `vega_routing_policy` set to `auto` (supported values: `auto`, `prefer_on_device`, `prefer_in_cloud`).
5. **Build & Run:**
   Select a physical iPhone (recommended for Apple Foundation Models on-device inference) and press **Cmd+R**.

---

## License

Distributed under the **Apache License 2.0**. See `LICENSE` for more information.
