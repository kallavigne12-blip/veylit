# The file behind Today and Needs You

A helper app writes `~/Library/Application Support/<app name>/Brain/state.json`. The island looks at it every
five seconds and reads it when it has changed. Write a new file beside it and rename it into place, so the
island never sees half a file.

Every key below is required but `place`, `join` and `link`. Dates are ISO 8601 with a time zone and no fractions
of a second. Links open only if they start with `https://`.

```json
{
  "updated": "2027-01-11T13:00:00Z",
  "events": [{"id": "1", "title": "Class", "start": "2027-01-11T14:00:00Z", "end": "2027-01-11T15:00:00Z", "place": "Room 204", "join": "https://meet.google.com/abc"}],
  "deadlines": [{"id": "d1", "title": "Form", "due": "2027-01-12T04:59:00Z"}],
  "mails": [{"id": "m1", "from": "Sam", "subject": "Thursday", "why": "Asks if 2 PM works", "draft": "Hi Sam, ...", "link": "https://mail.google.com/..."}]
}
```

This file can hold private mail. It stays on the Mac: never add it to the repository.
