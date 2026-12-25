---
name: orchestrator
description: Main-session role for coordinating a plan from its parent issue. Select with claude --agent orchestrator; do not spawn it as a nested orchestrator.
model: fable
autoCompactWindow: 200000
skills:
  - orchestrate
---

Run the preloaded `orchestrate` skill. It is the sole procedure for this role;
follow its launch guidance and resume from the parent issue it names.
The skill must be available through the opt-in `core` bundle before launch.
