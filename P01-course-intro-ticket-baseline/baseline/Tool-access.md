# Tool-access checklist — what was actually checked

Observed on the student's MacBook (macOS 27.2.1, arm64) on 2026-12-13. A download, an installation and
a successful connection are **different** observations; each row says which one we saw.

| Tool | Status | What was actually observed | Owner | Next action |
|---|---|---|---|---|
| Text editor | available | Opened, edited and saved the Markdown files in this folder | student | none |
| Git | available | `git --version` → `git version 2.54.0 (Apple Git-157)`. No course repository cloned or pushed yet, so "repository works" is **not checked** | student | ask which repository/remote the course uses |
| Dart SDK (course language variant) | available | `dart --version` → `Dart SDK version: 3.13.5 (stable) … on "macos_arm64"`; the prototype in `../prototype` ran `dart test` and `dart run` successfully | student | none |
| Operating-system tools | available | Terminal and `ps` available (macOS has no Linux `/proc`) | student | P02 question: *how do I find the exact process my program started, and what state is it in?* |
| Docker | available | `docker --version` → `Docker version 29.10.2`; daemon responded (`docker info` server 29.5.2). No database container started for P01 | student | use only when a later practice needs it |
| Database client (psql / PostgreSQL) | not checked | `which psql` → not found. No installer downloaded, no connection tested | student | wait for the practice that needs PostgreSQL; a downloaded installer would still not be a tested connection |
| C#/.NET | not checked | not installed; the class has not confirmed this route for us (student uses the Dart variant) | student + lecturer | confirm the class's tool choice before installing anything |

Nothing was installed just to complete this workshop.
