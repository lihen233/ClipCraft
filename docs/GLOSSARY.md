# ClipCraft

A minimalist macOS-only clipboard history utility that captures text and images and pastes any selected item directly into the active input field.

## Language

**Clip** *(UI 中文：记录 / 剪贴记录)*:
A single captured clipboard item stored in **History**, representing either plain text or an image.
_Avoid_: Entry, record, item, snippet

**History** *(UI 中文：历史记录)*:
The ordered, bounded collection of recent **Clip**s persisted locally, sorted from most recently captured or pasted to oldest.
_Avoid_: Log, list, stack, cache

**Picker** *(UI 中文：面板)*:
The lightweight floating window summoned on demand via global shortcut or menu bar to browse, search, edit, and select a **Clip**.
_Avoid_: Popup, modal, popover, main window

**Direct Paste** *(UI 中文：直接粘贴)*:
The primary action of selecting a **Clip** from the **Picker**, writing it to the system clipboard, returning focus to the previous application, and triggering a paste into the active input field.
_Avoid_: Auto-paste, click-paste, insert

**Copy Only** *(UI 中文：仅复制)*:
The secondary action of placing a **Clip** onto the system clipboard and dismissing the **Picker** without triggering an automatic paste.
_Avoid_: Soft copy, silent paste

**Export** *(UI 中文：导出)*:
Writing one plain-text **Clip**'s unmodified text as a UTF-8 `.txt` file, triggered only from the **Picker**'s right-click menu: either into the **Export folder** as **Save as TXT**, or as the first step of **Send as File**.
_Avoid_: Save as, download, dump

**Export folder** *(UI 中文：导出目录)*:
The user-configurable destination folder for **Export**, defaulting to `~/Downloads`. **Send as File** writes here only when keep-a-copy is on.
_Avoid_: Output dir, save path

**Send as File** *(UI 中文：以文件发送)*:
**Export** followed by putting only the file URL on the system clipboard and triggering **Direct Paste**, so an application that accepts pasted files (for example, a chat app) receives an attachment instead of a pasted path.
_Avoid_: Share, push, export and paste

**Concealed Copy** *(UI 中文：隐私复制)*:
Clipboard content marked by a password manager or other application as sensitive or transient, which is excluded from **History**.
_Avoid_: Secret, ignored item, private clip
