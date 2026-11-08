# CHoMU Engine C++ source changes

Base: Godot 4.7.2-stable (commit ed1daf0, MIT).

- `chomu-engine-vs-godot-4.7.2-stable.patch`: all text changes to tracked files (`git apply` on a 4.7.2-stable checkout).
- `binary-changes/`: changed binary files (icons, splash) to copy over.
- `new-files/`: files CHoMU adds (editor/chomu, splash, Android editor assets). Template zips are not stored here; they are built from `templates/`.
No build objects, APKs, .so files or signing keys are included.
