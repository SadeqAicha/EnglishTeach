<p align="center">
  <img src="docs/images/banner.jpg" alt="TeachEnglish Banner" width="100%" />
</p>

<h1 align="center">TeachEnglish</h1>

<p align="center">
  <strong>AI-Powered English Teaching & Learning Platform</strong><br/>
  A full-stack mobile & web application built with <strong>Flutter</strong>, <strong>Django REST Framework</strong>, <strong>Django Channels (WebSockets)</strong>, and <strong>Groq AI</strong>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Django-4.2-092E20?style=for-the-badge&logo=django&logoColor=white" alt="Django" />
  <img src="https://img.shields.io/badge/DRF-3.15-A30000?style=for-the-badge&logo=django&logoColor=white" alt="DRF" />
  <img src="https://img.shields.io/badge/WebSockets-Channels_4-1E3A8A?style=for-the-badge" alt="Channels" />
  <img src="https://img.shields.io/badge/Riverpod-2.5-3B82C4?style=for-the-badge" alt="Riverpod" />
</p>

---

## Overview

**TeachEnglish** connects **Teachers** and **Students** in an interactive English learning environment. Teachers can create classes, build rich multimedia lessons (with AI generation), generate adaptive quizzes, launch **real-time live duel challenges**, and track student progress with AI-assisted error analysis. Students can join classes via invite codes, read lessons, complete quizzes & targeted exercises, compete in live challenges, and discuss via threaded comments.

## Screenshots

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/screen_dashboard.png" alt="Teacher Dashboard" width="230" /><br/>
      <sub><strong>Teacher Dashboard</strong></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/screen_class.png" alt="Class Feed" width="230" /><br/>
      <sub><strong>Class Page (MGSI)</strong></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/screen_lesson_editor.png" alt="Lesson Editor" width="230" /><br/>
      <sub><strong>Rich Lesson Editor</strong></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/screen_ai_generation.png" alt="AI Generation" width="230" /><br/>
      <sub><strong>AI Generation Overlay</strong></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/screen_quiz_detail.png" alt="Quiz Detail & Missed Questions" width="230" /><br/>
      <sub><strong>Quiz Detail & Error Stats</strong></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/screen_live_challenge.png" alt="Live Challenge" width="230" /><br/>
      <sub><strong>Live Challenge</strong></sub>
    </td>
  </tr>
</table>

---

## Key Features

### For Teachers
- **Class Management**: Create/edit classes, upload cover images, share auto-generated class codes, and manage enrolled students.
- **Rich Lesson Editor + AI Generator**:
  - Block-based rich editor powered by `flutter_quill` (Sections, Grammar Rules, Vocabulary lists, Dialogues, Reading passages, Fill-in-the-gaps, Images, Audio, PDFs).
  - **AI Lesson Generation** (`/api/lessons/generate/`): Describe a topic and generate tailored, structured lesson blocks with an animated AI generation overlay.
  - Drafts & multi-class audience targeting (*All Classes* or selected classes).
- **Quiz Builder + AI Quiz Generator**:
  - Generate Multiple Choice, True/False, or Fill-in-the-blank quizzes by topic & CEFR level (`A1`–`C2`), or create manually.
  - Review, edit questions, preview, publish, and inspect class error reports & leaderboards.
- **Live Challenges (Real-Time)**:
  - Launch live quiz challenges for a class, monitor connected students, advance questions, view live standings, and cancel/end early via WebSockets.
- **Announcements & Polls**: Post class announcements with attachments and interactive polls.

### For Students
- **Class Feed**: Join classes using a class code, browse posts/materials, lessons, quizzes, and view classmates.
- **Interactive Lessons**: Clean reader with progress bar, inline fill-in-the-gaps practice, and media viewer (PDFs via `pdfrx`, images, audio).
- **Quizzes & Targeted Exercises**: Take timed quizzes, review corrections, view detailed error reports, and practice weak areas with generated exercises.
- **Live Duel Challenges**: Join active class challenges in real time, answer under countdowns, and climb the live podium.
- **Comments & Notifications**: Threaded comments (reply, edit, delete) on lessons, quizzes, and announcements, plus real-time unread notification badges.
- **Profile Management**: Update profile photo (`/api/auth/avatar/`), display name, password, and account settings.

---

## Architecture

```mermaid
flowchart LR
    subgraph Client ["Flutter App (Android / iOS / Web)"]
        UI["Feature Screens\n(Teacher / Student / Challenges / Profile)"]
        State["Riverpod Providers\n& AppCache (SWR)"]
        Router["GoRouter\n(Role-based Shells)"]
        Net["Dio HTTP Client\n+ JWT AuthInterceptor"]
        WSClient["WebSocket Client\n(web_socket_channel)"]
        UI --> State --> Net
        UI --> Router
        UI --> WSClient
    end

    subgraph Server ["Django Backend (ASGI / Daphne)"]
        API["Django REST Framework\n(/api/*)"]
        WSSrv["Django Channels\n(ChallengeConsumer)"]
        AI["AI Client\n(Groq API)"]
        DB[("SQLite (dev)\nPostgreSQL (prod)")]
        Media["Media Storage\n(Covers, Avatars, Attachments)"]

        API --> DB
        API --> Media
        API --> AI
        WSSrv --> DB
    end

    Net <-->|"HTTPS / JSON + JWT"| API
    WSClient <-->|"WS /ws/challenges/:id/"| WSSrv
```

---

## Tech Stack

| Layer | Technologies |
| :--- | :--- |
| **Frontend** | Flutter, Dart, Riverpod (`flutter_riverpod`), `go_router`, `dio`, `flutter_secure_storage`, `flutter_quill`, `file_picker`, `pdfrx`, `web_socket_channel` |
| **Backend** | Python, Django `4.2.11`, Django REST Framework `3.15.1`, SimpleJWT, Django Channels `4.0.0`, Daphne `4.0.0`, Argon2, Pillow |
| **Database** | SQLite (local development) / PostgreSQL via `dj-database-url` & `psycopg2-binary` (production) |
| **AI Integration** | Groq Chat Completions API (`openai/gpt-oss-20b`) for quiz generation, lesson generation, and error analysis |

---

## Project Structure

```text
.
├── README.md
├── docs/
│   └── images/
│       ├── banner.jpg
│       ├── screen_dashboard.png
│       ├── screen_class.png
│       ├── screen_lesson_editor.png
│       ├── screen_ai_generation.png
│       ├── screen_quiz_detail.png
│       └── screen_live_challenge.png
├── backend/                    # Django + DRF + Channels API
│   ├── accounts/               # Custom User model, JWT auth, profile, avatar
│   ├── classes/                # Classes, enrollments, student roster
│   ├── content/                # Lessons, announcements, polls, materials, comments
│   ├── quizzes/                # Quizzes, questions, submissions, corrections
│   ├── exercises/              # Targeted remedial exercises
│   ├── challenges/             # Live real-time quiz duels (REST + WebSockets)
│   ├── analysis/               # Groq AI client & error analysis queue
│   ├── notifications/          # In-app notifications
│   ├── teachenglish/           # Django settings, ASGI/WSGI, URLs, media helpers
│   ├── manage.py
│   └── requirements.txt
└── flutter_app/                # Cross-platform Flutter application
    ├── lib/
    │   ├── core/
    │   │   ├── api/            # Dio client, JWT refresh interceptor, media helpers
    │   │   ├── auth/           # AuthState, TokenStorage
    │   │   ├── cache/          # In-memory stale-while-revalidate AppCache
    │   │   ├── providers/      # Global badge & challenge providers
    │   │   ├── router/         # GoRouter shells & guards
    │   │   ├── theme/          # AppTheme palette, gradients, popupMenuTheme
    │   │   └── widgets/        # Shared UI (AppDropdown, CommentsSection, AiGenerationOverlay, etc.)
    │   └── features/
    │       ├── auth/           # Login & Register
    │       ├── teacher/        # Dashboard, ClassDetail, LessonEditor, QuizBuilder/Review
    │       ├── student/        # Dashboard, ClassFeed, LessonView, QuizAttempt, Exercises
    │       ├── challenges/     # Challenges list, NewChallenge, Monitor, Duel
    │       ├── notifications/  # Notifications feed
    │       ├── profile/        # Profile & avatar editor
    │       └── shared/         # AllContent, Drafts, QuizDetail, AnnouncementDetail
    └── pubspec.yaml
```

---

## Getting Started

### 1. Backend Setup (Django)

```bash
cd backend
python -m venv venv
# Windows:
venv\Scripts\activate
# macOS / Linux:
# source venv/bin/activate

pip install -r requirements.txt
```

Create a `.env` file in `backend/` (based on `backend/.env.example`):

```env
SECRET_KEY=your-django-secret-key
DEBUG=True
ALLOWED_HOSTS=*
AI_API_KEY=your-groq-api-key
# Optional for PostgreSQL in production:
# DATABASE_URL=postgres://user:password@host:port/dbname
```

Apply migrations and start the ASGI server (supports both HTTP and WebSockets):

```bash
python manage.py migrate
python manage.py runserver 0.0.0.0:8000
# Or with Daphne for full ASGI WebSocket support:
# daphne -b 0.0.0.0 -p 8000 teachenglish.asgi:application
```

### 2. Frontend Setup (Flutter)

Update `kBaseUrl` in `flutter_app/lib/core/api/api_client.dart` to match your backend IP/host:

```dart
const String kBaseUrl = 'http://localhost:8000/api';
```

Install dependencies and run the app:

```bash
cd flutter_app
flutter pub get
flutter run
```

---

## Main API Endpoints

| Prefix | Module | Highlights |
| :--- | :--- | :--- |
| `/api/auth/` | `accounts` | `register/`, `login/`, `token/refresh/`, `me/`, `avatar/`, `change-password/`, `account/` |
| `/api/classes/` | `classes` | Class CRUD, cover upload, join/leave, `/classes/<id>/students/` |
| `/api/` | `content` | Lessons, `/lessons/generate/`, announcements, polls, materials, `/comments/` |
| `/api/` | `quizzes` | Quiz CRUD, `/quizzes/generate/`, publish, submit, results, error reports |
| `/api/challenges/` | `challenges` | Live challenges CRUD, start, cancel, WebSocket `/ws/challenges/<id>/` |
| `/api/notifications/` | `notifications` | User notifications & mark-as-read |
| `/api/analysis/` | `analysis` | AI-assisted submission error analysis |
