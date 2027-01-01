"""Fail closed regression for admitted interactive native picker UI and unchanged no-overwrite COM contract."""
from pathlib import Path
s=(Path(__file__).parent/'main.swift').read_text()
assert 'Use Windows dialog…' not in s and 'useWindowsDialog' not in s
save=s.split('final class InteractiveSavePickerDelegate:',1)[1]
assert 'pendingCollisionFallback' not in save
assert 'request.existingSaveTarget(filename, index: index, folder: folder)' in save
assert 'a.addButton(withTitle: "Choose another name")' in save
assert 'return nil\n    }\n    private func existingTarget' in save
assert 'if existingTarget(exact)' in save and 'throw NSError' in save
assert 'if existingTarget(url)' in save and 'a.runModal(); continue' in save
assert 'guard response == .OK else { terminal = Reply.cancelled; break }' in save
assert 'case "STOCK": finish(Reply.stock, notice: true)' in save
assert 'case "CANCEL": finish(Reply.cancelled)' in save
c=(Path(__file__).parent/'interactive-new-save.patch').read_text()
assert 'attr != INVALID_FILE_ATTRIBUTES || GetLastError() != ERROR_FILE_NOT_FOUND' in c
assert 'hr = events_OnFileOk(This);' in c
assert 'probe = native_new_save_result(This, fields[1])' in c
print('PASS no explicit Windows control; collision veto, retry, cancel, unsupported callback fallback, unchanged COM new-only guard')
