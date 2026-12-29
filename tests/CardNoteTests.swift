// Checks which cards a note becomes: how many, in which list, with what title and date.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   \(what)" : "  FAIL \(what)"); if !ok { failures += 1 } }

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Toronto")!
/// Monday, December 28, 2026, 9 PM.
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 21))!

func show(_ d: CardDraft) -> String {
    var when = "no date"
    if let date = d.date {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        when = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) + (d.hasTime ? String(format: " %02d:%02d", c.hour!, c.minute!) : "")
    }
    return "\(d.list.name) | \(d.title) | \(when) | \(d.kind.label ?? "none")"
}
func expect(_ note: String, _ cards: String..., courses: [String] = []) {
    let got = NoteReader.read(note, now: now, courses: courses, calendar: calendar).map(show)
    check(got == cards, note.replacingOccurrences(of: "\n", with: " / "))
    if got != cards { print("         wanted \(cards)\n         got    \(got)") }
}

print("What we agreed on")
expect("mini test chimie semaine prochaine mardi, meeting bcd just apres",
       "ÉVALUATIONS | Chimie: Mini test | 2027-01-05 | red", "CALENDAR | Meeting BCD | 2027-01-05 | blue")
expect("exam chimie feb 12 30%", "ÉVALUATIONS | Chimie: Exam (30%) | 2027-02-12 | red")
expect("remise rapport thermo vendredi", "ÉVALUATIONS | Thermo: Remise rapport | 2027-01-01 | orange")
expect("présentation marketing 20 janvier", "ÉVALUATIONS | Marketing: Présentation | 2027-01-20 | purple")
expect("projet 2 énergie 3 février", "ÉVALUATIONS | Énergie: Projet 2 | 2027-02-03 | orange")
expect("étudier chapitre 3 demain", "SCHOOL | Étudier chapitre 3 | 2026-12-29 | yellow")
expect("acheter des piles", "OTHER | Acheter des piles | no date | none")
expect("meeting bcd", "OTHER | Meeting BCD | no date | blue")

print("Exam words")
expect("quiz 2 stats jeudi", "ÉVALUATIONS | Stats: Quiz 2 | 2026-12-31 | red")
expect("intra droit civil 18 fév", "ÉVALUATIONS | Droit civil: Intra | 2027-02-18 | red")
expect("final thermo 30 avril 9h30", "ÉVALUATIONS | Thermo: Final | 2027-04-30 09:30 | red")
expect("examen final de thermo le 30 avril", "ÉVALUATIONS | Thermo: Examen final | 2027-04-30 | red")
expect("cp1 structure 18 fev", "ÉVALUATIONS | Structure: CP1 | 2027-02-18 | red")
expect("Written exam marketing jan 21, chapters 1 to 5 (20%)", "ÉVALUATIONS | Marketing: Written exam, chapters 1 to 5 (20%) | 2027-01-21 | red")
expect("présentation finale ABC mardi 12 janvier", "ÉVALUATIONS | ABC: Présentation finale | 2027-01-12 | purple")
expect("remise devoir 2 proba dimanche", "ÉVALUATIONS | Proba: Remise devoir 2 | 2027-01-03 | orange")
expect("Chimie: exam 12 février", "ÉVALUATIONS | Chimie: Exam | 2027-02-12 | red")
expect("Additive: Final essay TF 14 déc (20%)", "ÉVALUATIONS | Additive: Final essay TF (20%) | 2027-12-14 | red")
expect("exam mardi prochain pour le cours d'énergie", "ÉVALUATIONS | Énergie: Exam | 2027-01-05 | red")
expect("projet stats à remettre le 3 mars", "ÉVALUATIONS | Stats: Projet à remettre | 2027-03-03 | orange")
expect("final presentation thermo (10 min) 15 jan", "ÉVALUATIONS | Thermo: Final presentation, (10 min) | 2027-01-15 | purple")
expect("exam stats", "ÉVALUATIONS | Stats: Exam | no date | red")
expect("exam stats la semaine prochaine", "ÉVALUATIONS | Stats: Exam | no date | red")
expect("étudier exam stats demain", "SCHOOL | Étudier exam stats | 2026-12-29 | yellow")
expect("exam", "ÉVALUATIONS | Exam | no date | red")

print("Studying isn't a deadline")
expect("étude quiz thermo", "SCHOOL | Étude quiz thermo | no date | yellow")
expect("préparer présentation marketing jeudi", "SCHOOL | Préparer présentation marketing | 2026-12-31 | yellow")
expect("étudier exam stats demain, exam stats mardi", "SCHOOL | Étudier exam stats | 2026-12-29 | yellow", "ÉVALUATIONS | Stats: Exam | 2026-12-29 | red")

print("School, and what isn't")
expect("devoir 3 stats lundi", "SCHOOL | Devoir 3 stats | 2027-01-04 | none")
expect("lire notes algo", "OTHER | Lire notes algo | no date | yellow")
expect("lire notes algo", "SCHOOL | Lire notes algo | no date | yellow", courses: ["ALGO"])
expect("exam algo 12 fev", "ÉVALUATIONS | ALGO: Exam | 2027-02-12 | red", courses: ["ALGO"])
expect("Cours 1/2 structure", "SCHOOL | Cours 1/2 structure | no date | none")
expect("email prof demain", "SCHOOL | Email prof | 2026-12-29 | none")
expect("souper avec sam samedi 19h", "CALENDAR | Souper avec sam | 2027-01-02 19:00 | none")
expect("finir mon projet perso", "ÉVALUATIONS | Finir mon projet perso | no date | orange")

print("Events, and what you do for them")
expect("fete lea 9 janvier, fete sam 2 janvier, meeting bcd 2 janvier 14h30", "CALENDAR | Fete lea | 2027-01-09 | none",
       "CALENDAR | Fete sam | 2027-01-02 | none", "CALENDAR | Meeting BCD | 2027-01-02 14:30 | blue")
expect("fête léa sam 9 janvier", "CALENDAR | Fête léa | 2027-01-09 | none")
expect("souper sam 19h", "CALENDAR | Souper | 2027-01-02 19:00 | none")
expect("acheter cadeau lea 9 janvier", "OTHER | Acheter cadeau lea | 2027-01-09 | none")
expect("cadeau fete lea 9 janvier", "OTHER | Cadeau fete lea | 2027-01-09 | none")
expect("souper avec sam", "OTHER | Souper avec sam | no date | none")
expect("préparer meeting bcd jeudi", "OTHER | Préparer meeting BCD | 2026-12-31 | yellow")
expect("appeler maman demain", "OTHER | Appeler maman | 2026-12-29 | blue")
expect("dentiste 14 jan 10h", "CALENDAR | Dentiste | 2027-01-14 10:00 | none")
func long(_ note: String) -> Int? { NoteReader.read(note, now: now, calendar: calendar).first?.minutes }
check(long("meeting bcd jeudi 14h à 16h") == 120 && long("meeting bcd jeudi 14h-15h30") == 90 && long("meeting bcd jeudi 14h") == nil, "how long it takes")

print("How many cards")
expect("exam stats mardi et remise projet vendredi", "ÉVALUATIONS | Stats: Exam | 2026-12-29 | red", "ÉVALUATIONS | Remise projet | 2027-01-01 | orange")
expect("remise rapport et présentation vendredi", "ÉVALUATIONS | Remise rapport et présentation | 2027-01-01 | purple")
expect("acheter lait, appeler maman", "OTHER | Acheter lait | no date | none", "OTHER | Appeler maman | no date | blue")
expect("exam chimie, chapitres 1 à 5, 12 fév, 30%", "ÉVALUATIONS | Chimie: Exam, chapitres 1 à 5 (30%) | 2027-02-12 | red")
expect("- exam stats 12 jan\n- gym ce soir", "ÉVALUATIONS | Stats: Exam | 2027-01-12 | red", "OTHER | Gym | 2026-12-28 18:00 | none")
expect("demain, meeting fgh", "CALENDAR | Meeting FGH | 2026-12-29 | blue")
expect("quiz stats jeudi 10h puis meeting cc juste après le quiz", "ÉVALUATIONS | Stats: Quiz | 2026-12-31 10:00 | red", "CALENDAR | Meeting CC | 2026-12-31 | blue")
expect("test 6,7% thermo 4 mars", "ÉVALUATIONS | Thermo: Test (6,7%) | 2027-03-04 | red")
expect("", courses: [])
expect("   \n , ", courses: [])

print("Places")
func place(_ note: String, _ want: String?, _ title: String) {
    let got = NoteReader.read(note, now: now, calendar: calendar).first
    check(got?.place == want && got?.title == title, note)
    if got?.place != want || got?.title != title { print("         got    \(got?.place ?? "nowhere") | \(got?.title ?? "")") }
}
place("exam stats 12 jan 9h30 local B-314", "Local B-314", "Stats: Exam")
place("quiz thermo jeudi au local M 1010", "Local M 1010", "Thermo: Quiz")
place("exam chimie 12 fév, salle 302, 30%", "Salle 302", "Chimie: Exam (30%)")
place("meeting club C-536.4 mardi", "C-536.4", "Meeting club")
place("meeting local club", nil, "Meeting local club")
place("exam stats 12 jan", nil, "Stats: Exam")
check(NoteReader.read("gym demain, exam stats 12 jan 30%", now: now, calendar: calendar).map(\.words) == ["gym demain", "exam stats 12 jan 30%"], "keeps the words each card came from")

print("Dates")
expect("dentiste mardi", "CALENDAR | Dentiste | 2026-12-29 | none")
expect("dentiste mardi prochain", "CALENDAR | Dentiste | 2027-01-05 | none")
expect("dentist next tuesday", "CALENDAR | Dentist | 2027-01-05 | none")
expect("dentiste lundi", "CALENDAR | Dentiste | 2027-01-04 | none")
expect("dentiste mardi de la semaine prochaine", "CALENDAR | Dentiste | 2027-01-05 | none")
expect("dentist in 2 weeks", "CALENDAR | Dentist | 2027-01-11 | none")
expect("dentiste dans 3 jours", "CALENDAR | Dentiste | 2026-12-31 | none")
expect("dentiste après-demain à 14h", "CALENDAR | Dentiste | 2026-12-30 14:00 | none")
expect("dentiste après demain", "CALENDAR | Dentiste | 2026-12-30 | none")
expect("dentiste le 12", "CALENDAR | Dentiste | 2027-01-12 | none")
expect("dentiste mardi le 12", "CALENDAR | Dentiste | 2027-01-12 | none")
expect("dentist on jan 12th at 2pm", "CALENDAR | Dentist | 2027-01-12 14:00 | none")
expect("dentiste 2027-03-09", "CALENDAR | Dentiste | 2027-03-09 | none")
expect("dentiste 12/01", "CALENDAR | Dentiste | 2027-01-12 | none")
expect("dentiste 1er mars 2027", "CALENDAR | Dentiste | 2027-03-01 | none")
expect("dentiste 28 décembre", "CALENDAR | Dentiste | 2026-12-28 | none")
expect("dentiste mardi soir", "CALENDAR | Dentiste | 2026-12-29 18:00 | none")
expect("appel 22h", "CALENDAR | Appel | 2026-12-28 22:00 | blue")
expect("appel 8h", "CALENDAR | Appel | 2026-12-29 08:00 | blue")
expect("étude 3h stats", "SCHOOL | Étude 3h stats | no date | yellow")
expect("dentiste 30 février", "OTHER | Dentiste 30 février | no date | none")
expect("vacances 12 au 14 mars", "OTHER | Vacances | 2027-03-12 | none")

print(failures == 0 ? "Card note: all passed" : "Card note: \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
