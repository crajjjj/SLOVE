// Build-time tests of the pure core, run against the SHIPPED files:
//   core-tests <dist\SKSE\Plugins\SLOVE>
// The plugin rewrites the user's config in place, so the property that matters is
// "an edit changes exactly what was asked and nothing else". No test framework:
// CHECK counts failures and main returns non-zero when there are any.

#include "core/ConfigDoc.h"
#include "core/I18n.h"
#include "core/Labels.h"
#include "core/Model.h"
#include "core/Schema.h"
#include "core/Strip.h"
#include "core/Thrust.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

#ifndef WIN32_LEAN_AND_MEAN
#	define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#	define NOMINMAX
#endif
#include <windows.h>  // one test holds the file open the way another program would

namespace fs = std::filesystem;
using namespace Core;

namespace
{
	int g_checks = 0;
	int g_failures = 0;

	void Check(bool a_ok, std::string_view a_what, std::string_view a_detail = {})
	{
		++g_checks;
		if (!a_ok) {
			++g_failures;
			std::cout << "FAIL: " << a_what;
			if (!a_detail.empty()) {
				std::cout << " [" << a_detail << "]";
			}
			std::cout << "\n";
		}
	}

	std::string ReadAll(const fs::path& a_file)
	{
		std::ifstream in{ a_file, std::ios::binary };
		return { std::istreambuf_iterator<char>{ in }, std::istreambuf_iterator<char>{} };
	}

	void WriteAll(const fs::path& a_file, std::string_view a_text)
	{
		std::ofstream out{ a_file, std::ios::binary | std::ios::trunc };
		out.write(a_text.data(), static_cast<std::streamsize>(a_text.size()));
	}

	std::vector<std::string> Lines(std::string_view a_text)
	{
		std::vector<std::string> lines;
		std::size_t              start = 0;
		while (start <= a_text.size()) {
			const auto end = a_text.find('\n', start);
			if (end == std::string_view::npos) {
				lines.emplace_back(a_text.substr(start));
				break;
			}
			lines.emplace_back(a_text.substr(start, end - start));
			start = end + 1;
		}
		return lines;
	}

	std::size_t Count(std::string_view a_text, std::string_view a_what)
	{
		std::size_t n = 0;
		for (auto at = a_text.find(a_what); at != std::string_view::npos; at = a_text.find(a_what, at + a_what.size())) {
			++n;
		}
		return n;
	}

	bool HasBareLf(std::string_view a_text)
	{
		for (std::size_t i = 0; i < a_text.size(); ++i) {
			if (a_text[i] == '\n' && (i == 0 || a_text[i - 1] != '\r')) {
				return true;
			}
		}
		return false;
	}

	// a different value of the same kind
	Scalar Other(const Scalar& a_value)
	{
		if (const auto* i = std::get_if<std::int64_t>(&a_value)) {
			return *i + 1;
		}
		if (const auto* f = std::get_if<double>(&a_value)) {
			return *f + 0.5;
		}
		if (const auto* s = std::get_if<std::string>(&a_value)) {
			return *s + "x";
		}
		return !std::get<bool>(a_value);
	}

	bool Ascii(std::string_view a_text)
	{
		return std::all_of(a_text.begin(), a_text.end(), [](unsigned char c) { return c < 128; });
	}

	// ---------------------------------------------------------------- ConfigDoc

	void TestDocument(const std::string& a_original)
	{
		ConfigDoc doc;
		Check(doc.LoadText(a_original), "SLOVE.toml parses", doc.Error());
		if (!doc.Ok()) {
			return;
		}
		const auto entries = doc.Entries();
		Check(entries.size() >= 100, "SLOVE.toml holds its settings", std::to_string(entries.size()) + " scalars");
		Check(!doc.Sections().empty(), "SLOVE.toml has sections");

		std::unordered_set<std::string> seen;
		for (const auto& entry : entries) {
			Check(seen.insert(entry.key).second, "no key appears twice", entry.key);
		}
		for (std::size_t i = 1; i < entries.size(); ++i) {
			Check(entries[i - 1].line <= entries[i].line, "entries are in file order", entries[i].key);
		}

		const bool        crlf = !HasBareLf(a_original) && Count(a_original, "\r\n") > 0;
		const auto        originalLines = Lines(a_original);
		const std::size_t originalBreaks = Count(a_original, "\n");

		// Strings are the one kind whose text can change without the value changing:
		// toml++ writes 'TongueOn' where the shipped file says "TongueOn", and
		// TomlEdit's validation only accepts toml++'s own spelling. Same value, same
		// as AudioUtil's TomlUtil.SetString does. So the byte-for-byte checks below
		// cover numbers (113 of the 115 keys); strings are checked by value. The
		// menu never writes a row that was not edited, so an untouched string keeps
		// its quotes.
		for (const auto& entry : entries) {
			const bool text = KindOf(entry.value) == Kind::String;
			// 1. writing a key's own value back changes nothing: the literal we
			//    produce is the literal the file already holds
			{
				ConfigDoc copy;
				copy.LoadText(a_original);
				Check(copy.Apply({ { entry.key, entry.value } }), "re-setting a value is accepted", entry.key);
				if (text) {
					const auto* same = copy.Find(entry.key);
					Check(same && same->value == entry.value, "re-setting a string keeps its value", entry.key);
				} else {
					Check(copy.Text() == a_original, "re-setting a value leaves the file byte-identical", entry.key);
				}
			}
			// 2. a real change touches exactly that one line and keeps its comment
			{
				ConfigDoc copy;
				copy.LoadText(a_original);
				const Scalar changed = Other(entry.value);
				Check(copy.Apply({ { entry.key, changed } }), "a changed value is accepted", entry.key);
				const auto lines = Lines(copy.Text());
				Check(lines.size() == originalLines.size(), "a change adds or removes no line", entry.key);
				if (lines.size() == originalLines.size()) {
					std::size_t differing = 0;
					std::size_t at = 0;
					for (std::size_t i = 0; i < lines.size(); ++i) {
						if (lines[i] != originalLines[i]) {
							++differing;
							at = i;
						}
					}
					Check(differing == 1, "a change touches exactly one line", entry.key);
					if (differing == 1) {
						Check(at + 1 == entry.line, "the changed line is the key's line", entry.key);
						const auto hashOld = originalLines[at].find('#');
						const auto hashNew = lines[at].find('#');
						if (hashOld != std::string::npos && KindOf(entry.value) != Kind::String) {
							Check(hashNew != std::string::npos && originalLines[at].substr(hashOld) == lines[at].substr(hashNew),
								"the line's comment survives a change", entry.key);
						}
					}
				}
				Check(Count(copy.Text(), "\n") == originalBreaks, "a change keeps the line count", entry.key);
				Check(!crlf || !HasBareLf(copy.Text()), "a change keeps CRLF line endings", entry.key);
				const auto* now = copy.Find(entry.key);
				Check(now && now->value == changed, "the new value reads back", entry.key);
				Check(now && KindOf(now->value) == KindOf(entry.value), "a change keeps the value's type", entry.key);
				// 3. and changing it back restores the file exactly
				Check(copy.Apply({ { entry.key, entry.value } }), "changing a value back is accepted", entry.key);
				if (text) {
					const auto* back = copy.Find(entry.key);
					Check(back && back->value == entry.value, "changing a string back restores its value", entry.key);
				} else {
					Check(copy.Text() == a_original, "changing a value back restores the file byte for byte", entry.key);
				}
			}
		}

		// 4. a batch (reset page) is one edit: change everything, then everything back
		{
			ConfigDoc         copy;
			std::vector<Edit> forward;
			std::vector<Edit> back;
			copy.LoadText(a_original);
			for (const auto& entry : entries) {
				if (KindOf(entry.value) == Kind::String) {
					continue;  // by value only, see above
				}
				forward.emplace_back(entry.key, Other(entry.value));
				back.emplace_back(entry.key, entry.value);
			}
			Check(copy.Apply(forward), "a batch of changes is accepted");
			Check(copy.Text() != a_original, "a batch of changes changes the file");
			Check(copy.Apply(back) && copy.Text() == a_original, "a batch reset restores the file byte for byte");
		}

		// 5. a key deleted from the file is re-inserted under its own header
		for (const auto& entry : { entries.front(), entries[entries.size() / 2], entries.back() }) {
			auto lines = Lines(a_original);
			lines.erase(lines.begin() + static_cast<std::ptrdiff_t>(entry.line - 1));
			std::string without;
			for (std::size_t i = 0; i < lines.size(); ++i) {
				without += lines[i];
				if (i + 1 < lines.size()) {
					without += '\n';
				}
			}
			ConfigDoc copy;
			Check(copy.LoadText(without) && copy.Find(entry.key) == nullptr, "a deleted key is gone", entry.key);
			Check(copy.Apply({ { entry.key, entry.value } }), "a missing key can be added", entry.key);
			const auto* now = copy.Find(entry.key);
			Check(now && now->value == entry.value, "the added key reads back", entry.key);
			Check(now && now->section == entry.section, "the added key lands in its own section", entry.key);
			Check(!crlf || !HasBareLf(copy.Text()), "an added key gets the file's line ending", entry.key);
			Check(copy.Entries().size() == entries.size(), "adding one key adds exactly one", entry.key);
		}

		// 6. a broken file is never "fixed"
		{
			ConfigDoc broken;
			Check(!broken.LoadText("[voice\npcvolume = 60\n"), "a file that does not parse is refused");
			Check(!broken.Apply({ { "voice.pcvolume", std::int64_t{ 10 } } }), "a refused file accepts no edit");
			Check(!broken.Save(), "a refused file is never written");
		}
	}

	void TestLiterals()
	{
		Check(Literal(Scalar{ 3.0 }) == "3.0", "a whole float keeps its decimal point", Literal(Scalar{ 3.0 }));
		Check(Literal(Scalar{ FromFloat(0.1f) }) == "0.1", "0.1f is written as 0.1", Literal(Scalar{ FromFloat(0.1f) }));
		Check(Literal(Scalar{ FromFloat(0.65f) }) == "0.65", "0.65f is written as 0.65", Literal(Scalar{ FromFloat(0.65f) }));
		Check(Literal(Scalar{ FromFloat(2048.0f) }) == "2048.0", "2048f is written as 2048.0", Literal(Scalar{ FromFloat(2048.0f) }));
		Check(Literal(Scalar{ std::int64_t{ 1 } }) == "1", "a flag is written as an int, never as true");
		Check(SameValue(Scalar{ std::int64_t{ 18 } }, Scalar{ 18.0 }), "18 and 18.0 are the same value");
		Check(!SameValue(Scalar{ std::int64_t{ 1 } }, Scalar{ true }), "1 and true are not the same value");
		ConfigDoc doc;
		doc.LoadText("[a]\nflag = 1\nname = \"x\"\n");
		Check(doc.Apply({ { "a.flag", std::int64_t{ 0 } } }) && doc.Text() == "[a]\nflag = 0\nname = \"x\"\n", "an int edit is a one-character splice");
		Check(doc.Apply({ { "a.name", std::string{ "My Mod.esp|0x12AB, Other.esp|801" } } }), "a list of forms is a plain string");
		const auto* name = doc.Find("a.name");
		Check(name && std::get<std::string>(name->value) == "My Mod.esp|0x12AB, Other.esp|801", "the string reads back");
	}

	// ------------------------------------------------------------------- Schema

	void TestSchema(const fs::path& a_dir, const std::string& a_original)
	{
		const auto file = a_dir / "SLOVE_Menu.toml";
		if (!fs::exists(file)) {
			std::cout << "note: no SLOVE_Menu.toml in " << a_dir.string() << " - schema checks skipped\n";
			return;
		}
		Schema schema;
		Check(schema.Load(file), "SLOVE_Menu.toml parses", schema.Error());
		ConfigDoc doc;
		doc.LoadText(a_original);
		Check(!schema.Pages().empty(), "the schema names its pages");
		for (const auto& page : schema.Pages()) {
			Check(std::find(doc.Sections().begin(), doc.Sections().end(), page.section) != doc.Sections().end(),
				"a schema page is a section of SLOVE.toml", page.section);
			Check(Ascii(page.title) && Ascii(page.note), "page text is ASCII", page.section);
		}
		std::unordered_set<std::string> described;
		for (const auto& spec : schema.Settings()) {
			described.insert(spec.key);
			const auto* entry = doc.Find(spec.key);
			Check(entry != nullptr, "a schema key exists in SLOVE.toml", spec.key);
			if (!entry) {
				continue;
			}
			const auto kind = KindOf(entry->value);
			bool       fits = false;
			switch (spec.control) {
			case Control::Flag:
			case Control::Int:
			case Control::Percent:
				fits = kind == Kind::Int;
				break;
			case Control::Float:
				fits = kind == Kind::Float;
				break;
			case Control::Text:
				fits = kind == Kind::String;
				break;
			default:
				break;
			}
			Check(fits, "a schema control fits the value's type", spec.key + " is " + ControlName(spec.control));
			if (spec.control == Control::Flag) {
				const auto v = std::get<std::int64_t>(entry->value);
				Check(v == 0 || v == 1, "a flag ships as 0 or 1", spec.key);
			}
			double number = 0.0;
			if (const auto* i = std::get_if<std::int64_t>(&entry->value)) {
				number = static_cast<double>(*i);
			} else if (const auto* f = std::get_if<double>(&entry->value)) {
				number = *f;
			}
			if (kind == Kind::Int || kind == Kind::Float) {
				Check(!spec.min || number >= *spec.min, "the shipped value is not below min", spec.key);
				Check(!spec.max || number <= *spec.max, "the shipped value is not above max", spec.key);
				Check(!spec.min || !spec.max || *spec.min < *spec.max, "min is below max", spec.key);
			}
			Check(!spec.label.empty(), "a setting has a label", spec.key);
			Check(!spec.group.empty(), "a setting has a group", spec.key);
			Check(Ascii(spec.label) && Ascii(spec.tip) && Ascii(spec.group) && Ascii(spec.unit), "setting text is ASCII", spec.key);
			Check(spec.label.find("##") == std::string::npos, "a label has no ## (ImGui id marker)", spec.key);
			Check(spec.tip.find('\n') == std::string::npos, "a tip is one line", spec.key);
		}
		for (const auto& entry : doc.Entries()) {
			Check(described.contains(entry.key), "every SLOVE.toml key is described by the schema", entry.key);
		}
	}

	// -------------------------------------------------------------------- Model

	void TestModel(const fs::path& a_dir, const std::string& a_original)
	{
		const auto work = fs::temp_directory_path() / "slove-core-tests";
		std::error_code ec;
		fs::remove_all(work, ec);
		fs::create_directories(work, ec);
		WriteAll(work / "SLOVE.toml", a_original);
		WriteAll(work / "SLOVE.defaults.toml", a_original);  // what build.ps1 generates
		if (fs::exists(a_dir / "SLOVE_Menu.toml")) {
			fs::copy_file(a_dir / "SLOVE_Menu.toml", work / "SLOVE_Menu.toml", fs::copy_options::overwrite_existing, ec);
		}

		Model model;
		Check(model.Load(work), "the model loads", model.Error());
		ConfigDoc doc;
		doc.LoadText(a_original);
		Check(model.Rows().size() == doc.Entries().size(), "one row per key");
		Check(model.HasDefaults(), "the defaults load");

		std::size_t placed = 0;
		for (const auto& page : model.Pages()) {
			for (const auto& group : page.groups) {
				placed += group.rows.size();
				for (const auto index : group.rows) {
					Check(model.Rows()[index].section == page.section, "a row sits on its section's page", model.Rows()[index].key);
				}
			}
		}
		Check(placed == model.Rows().size(), "every row is on exactly one page", std::to_string(placed));
		for (const auto& row : model.Rows()) {
			Check(row.control != Control::Auto, "every row has a control", row.key);
			Check(row.inFile && !row.Dirty() && row.AtDefault(), "a fresh install shows no change", row.key);
			if (row.control == Control::Flag || row.control == Control::Percent) {
				Check(KindOf(row.saved) == Kind::Int, "a flag or percent row holds an int", row.key);
			}
		}

		// one edit -> one write, one changed line, and the row settles
		auto* volume = model.Find("voice.pcvolume");
		Check(volume != nullptr, "voice.pcvolume has a row");
		if (volume) {
			const auto index = static_cast<std::size_t>(volume - model.Rows().data());
			volume->edit = std::int64_t{ 37 };
			Check(volume->Dirty(), "an edited row is dirty");
			Check(model.Commit({ index }), "the edit commits");
			Check(model.Writes() == 1, "one commit is one write");
			Check(!volume->Dirty() && !volume->AtDefault(), "the row settles off its default");
			const auto onDisk = ReadAll(work / "SLOVE.toml");
			Check(onDisk != a_original && onDisk.size() == a_original.size(), "the file changed in place (60 -> 37)");
			Check(model.Commit({ index }) && model.Writes() == 1, "committing a clean row writes nothing");
			Check(!model.Refresh(), "re-reading our own write is not an outside change");

			// a hand edit made while the menu is closed must survive our next write
			auto edited = ReadAll(work / "SLOVE.toml");
			const auto at = edited.find("partnervolume = 60");
			Check(at != std::string::npos, "the fixture still has partnervolume = 60");
			if (at != std::string::npos) {
				edited.replace(at, 18, "partnervolume = 61");
				WriteAll(work / "SLOVE.toml", edited);
				volume = model.Find("voice.pcvolume");
				volume->edit = std::int64_t{ 38 };
				Check(model.Commit({ static_cast<std::size_t>(volume - model.Rows().data()) }), "a commit after an outside edit succeeds");
				const auto after = ReadAll(work / "SLOVE.toml");
				Check(after.find("partnervolume = 61") != std::string::npos, "the outside edit survives our write");
				Check(model.Refresh() == false, "after the commit the model matches the disk");
				const auto* partner = model.Find("voice.partnervolume");
				Check(partner && partner->saved == Scalar{ std::int64_t{ 61 } }, "a refresh shows the outside edit");
			}

			// reset everything -> the shipped file, byte for byte
			std::vector<std::size_t> all(model.Rows().size());
			for (std::size_t i = 0; i < all.size(); ++i) {
				all[i] = i;
			}
			model.ResetToDefault(all);
			Check(model.Commit(all), "reset to defaults commits");
			Check(ReadAll(work / "SLOVE.toml") == a_original, "reset to defaults restores the shipped file byte for byte");
		}

		// a key the user's file lacks: shown at the shipped value, flagged, addable
		{
			auto       lines = Lines(a_original);
			const auto entry = *doc.Find("voice.pcvolume");
			lines.erase(lines.begin() + static_cast<std::ptrdiff_t>(entry.line - 1));
			std::string without;
			for (std::size_t i = 0; i < lines.size(); ++i) {
				without += lines[i];
				if (i + 1 < lines.size()) {
					without += '\n';
				}
			}
			WriteAll(work / "SLOVE.toml", without);
			Model missing;
			Check(missing.Load(work), "the model loads a file with a key missing");
			Check(missing.Rows().size() == doc.Entries().size(), "the missing key still has a row");
			auto* row = missing.Find("voice.pcvolume");
			Check(row && !row->inFile && !row->Dirty(), "the missing key is flagged, not dirty");
			if (row) {
				const auto index = static_cast<std::size_t>(row - missing.Rows().data());
				Check(missing.Commit({ index }) && missing.Writes() == 0, "a plain commit does not add it");
				Check(missing.Commit({ index }, true) && missing.Writes() == 1, "adding it writes once");
				Check(row->inFile, "the row is in the file now");
				ConfigDoc after;
				after.Load(work / "SLOVE.toml");
				const auto* added = after.Find("voice.pcvolume");
				Check(added && added->value == entry.value && added->section == "voice", "the key is back under [voice]");
			}
		}

		// no schema and no defaults: still one plain field per key
		{
			fs::remove(work / "SLOVE_Menu.toml", ec);
			fs::remove(work / "SLOVE.defaults.toml", ec);
			WriteAll(work / "SLOVE.toml", a_original);
			Model bare;
			Check(bare.Load(work), "the model loads without schema and defaults");
			Check(bare.Rows().size() == doc.Entries().size(), "without a schema every key still has a row");
			Check(bare.Pages().size() == doc.Sections().size(), "without a schema there is one page per section");
			for (const auto& row : bare.Rows()) {
				Check(!row.known && row.control != Control::Auto && !row.label.empty(), "an undescribed key renders generically", row.key);
			}
		}

		// a file that does not parse: no pages, nothing written
		{
			WriteAll(work / "SLOVE.toml", "[voice\npcvolume = 60\n");
			Model broken;
			Check(!broken.Load(work) && broken.Pages().empty() && !broken.Error().empty(), "a broken file gives an error and no pages");
		}
		fs::remove_all(work, ec);
	}
	// --------------------------------------------------------------- Rewrite
	// ConfigDoc::Rewrite is the one way the menu changes the file. These are the
	// cases a code review found: each was a lost edit, a blocked batch or a way
	// to write over something the user had put there.

	void TestRewrite(const fs::path& a_dir, const std::string& a_original)
	{
		const auto      work = fs::temp_directory_path() / "slove-core-tests-rewrite";
		std::error_code ec;
		fs::remove_all(work, ec);
		fs::create_directories(work, ec);
		const auto file = work / "SLOVE.toml";

		ConfigDoc shipped;
		shipped.LoadText(a_original);
		const auto* shippedVolume = shipped.Find("voice.pcvolume");
		Check(shippedVolume != nullptr, "the shipped file has voice.pcvolume");
		if (!shippedVolume) {
			return;
		}
		const Scalar volumeWas = shippedVolume->value;
		std::vector<Outcome> outcomes;

		// one exclusive read-splice-write changes one line of the real file
		WriteAll(file, a_original);
		{
			ConfigDoc doc;
			Check(doc.Rewrite(file, { { "voice.pcvolume", std::int64_t{ 41 } } }, outcomes), "a rewrite succeeds", doc.Error());
			Check(outcomes.size() == 1 && outcomes[0] == Outcome::Written, "the edit is reported as written");
			const auto after = ReadAll(file);
			Check(after == doc.Text(), "after a rewrite the document is what the disk holds");
			const auto  was = Lines(a_original);
			const auto  now = Lines(after);
			std::size_t changed = 0;
			for (std::size_t i = 0; i < was.size() && i < now.size(); ++i) {
				changed += was[i] != now[i] ? 1 : 0;
			}
			Check(was.size() == now.size() && changed == 1, "a rewrite changes exactly one line");
			Check(doc.Rewrite(file, { { "voice.pcvolume", volumeWas } }, outcomes) && ReadAll(file) == a_original,
				"rewriting the value back restores the file byte for byte");
		}

		// an edit that cannot be made is refused alone; the others still go in
		{
			ConfigDoc               doc;
			const std::vector<Edit> edits{ { "voice", std::int64_t{ 1 } }, { "sfx.volume", std::int64_t{ 33 } } };
			Check(doc.Rewrite(file, edits, outcomes), "a batch with one impossible edit still completes", doc.Error());
			Check(outcomes.size() == 2 && outcomes[0] == Outcome::Refused && outcomes[1] == Outcome::Written,
				"the impossible edit is refused, the other is written");
			const auto* volume = doc.Find("sfx.volume");
			Check(volume && volume->value == Scalar{ std::int64_t{ 33 } }, "the possible edit reached the file");
			const auto* kept = doc.Find("voice.pcvolume");
			Check(kept && Identical(kept->value, volumeWas), "the refused edit left its table alone");
		}

		// "add" never overwrites a value that is there
		{
			WriteAll(file, a_original);
			ConfigDoc doc;
			Check(doc.Rewrite(file, { { "voice.pcvolume", std::int64_t{ 5 }, true } }, outcomes) && outcomes[0] == Outcome::Kept,
				"an add keeps a key the file already holds");
			Check(ReadAll(file) == a_original, "and writes nothing");
			Check(doc.Rewrite(file, { { "voice.brandnewkey", std::int64_t{ 5 }, true } }, outcomes) && outcomes[0] == Outcome::Written,
				"an add writes a key the file lacks");
			ConfigDoc after;
			after.Load(file);
			const auto* added = after.Find("voice.brandnewkey");
			Check(added && added->section == "voice" && added->value == Scalar{ std::int64_t{ 5 } }, "the added key sits under [voice]");
			Check(after.Entries().size() == shipped.Entries().size() + 1, "adding one key adds exactly one");
		}

		// while another program holds the file open, it is neither read nor written
		{
			WriteAll(file, a_original);
			const HANDLE other = ::CreateFileW(file.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
				nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
			Check(other != INVALID_HANDLE_VALUE, "the test can hold the file open");
			ConfigDoc doc;
			Check(!doc.Rewrite(file, { { "voice.pcvolume", std::int64_t{ 12 } } }, outcomes) && outcomes.size() == 1 &&
					  outcomes[0] == Outcome::Refused && !doc.Error().empty(),
				"a file held open elsewhere is not rewritten");
			if (other != INVALID_HANDLE_VALUE) {
				::CloseHandle(other);
			}
			Check(ReadAll(file) == a_original, "and it is untouched");
			Check(doc.Rewrite(file, { { "voice.pcvolume", std::int64_t{ 12 } } }, outcomes) && outcomes[0] == Outcome::Written,
				"once it is released the same edit goes in");
		}

		// a file that does not parse is never "fixed"; a missing one is not created
		{
			const std::string broken = "[voice\npcvolume = 60\n";
			WriteAll(file, broken);
			ConfigDoc doc;
			Check(!doc.Rewrite(file, { { "voice.pcvolume", std::int64_t{ 10 } } }, outcomes) && ReadAll(file) == broken,
				"a file that does not parse is never rewritten");
			Check(!doc.Rewrite(work / "nope.toml", { { "voice.pcvolume", std::int64_t{ 10 } } }, outcomes) && !fs::exists(work / "nope.toml"),
				"a missing file is not created");
		}

		// non-ASCII text on the value's line: toml++ counts columns in code points,
		// so a byte-column splice comes out short (and is refused); ours must not
		{
			const std::string name = "\xD0\x9C\xD0\xBE\xD0\xB4.esp|000800";  // a Cyrillic plugin name
			const std::string start = "[expressions]\r\nahegaoitems = \"\" # yield list\r\nenabletongue = 1\r\n";
			WriteAll(file, start);
			ConfigDoc doc;
			Check(doc.Rewrite(file, { { "expressions.ahegaoitems", name } }, outcomes) && outcomes[0] == Outcome::Written,
				"a non-ASCII string is written");
			Check(doc.Rewrite(file, { { "expressions.ahegaoitems", name + ", Other.esp|801" } }, outcomes) && outcomes[0] == Outcome::Written,
				"a non-ASCII string can be edited again", doc.Error());
			const auto* items = doc.Find("expressions.ahegaoitems");
			Check(items && items->value == Scalar{ name + ", Other.esp|801" }, "and reads back whole");
			const auto after = ReadAll(file);
			Check(after.find("# yield list\r\nenabletongue = 1\r\n") != std::string::npos && !HasBareLf(after),
				"its comment, its neighbour and the line endings are untouched");
			Check(doc.Rewrite(file, { { "expressions.ahegaoitems", std::string{} }, { "expressions.enabletongue", std::int64_t{ 0 } } }, outcomes) &&
					  outcomes[0] == Outcome::Written && outcomes[1] == Outcome::Written,
				"a batch that touches it is not blocked by it");

			// the same skew, begin and end, for a value that FOLLOWS non-ASCII text
			const std::string inlineStart = "milk = { note = \"\xD0\xB6\xD0\xB6\", enable = 0 }\n";
			WriteAll(file, inlineStart);
			Check(doc.Rewrite(file, { { "milk.enable", std::int64_t{ 1 } } }, outcomes) && outcomes[0] == Outcome::Written,
				"a value after non-ASCII text on its line is written");
			Check(ReadAll(file) == "milk = { note = \"\xD0\xB6\xD0\xB6\", enable = 1 }\n", "and only its own character changed");
		}

		// a setting in an inline table is a setting like any other
		{
			WriteAll(file, "milk = { enable = 0 }\n[voice]\npcvolume = 60\n");
			ConfigDoc doc;
			Check(doc.Load(file), "a file with an inline table loads");
			const auto* enable = doc.Find("milk.enable");
			Check(enable && enable->section == "milk" && enable->value == Scalar{ std::int64_t{ 0 } }, "a key in an inline table is listed");
			Check(doc.Rewrite(file, { { "milk.enable", std::int64_t{ 1 }, true } }, outcomes) && outcomes[0] == Outcome::Kept,
				"so an add does not overwrite it");
		}

		Check(Identical(Scalar{ std::nan("") }, Scalar{ std::nan("") }), "a NaN is identical to a NaN (never dirty for ever)");
		Check(!Identical(Scalar{ std::int64_t{ 1 } }, Scalar{ 1.0 }), "1 and 1.0 are the same value but not identical");

		// ---- the same through the model
		WriteAll(work / "SLOVE.defaults.toml", a_original);
		const bool haveSchema = fs::exists(a_dir / "SLOVE_Menu.toml");
		if (haveSchema) {
			fs::copy_file(a_dir / "SLOVE_Menu.toml", work / "SLOVE_Menu.toml", fs::copy_options::overwrite_existing, ec);
		}
		const std::string volumeLine = "\npcvolume = " + Literal(volumeWas);
		Check(Count(a_original, volumeLine) == 1, "the fixture has one pcvolume line");

		// an int key someone wrote as a float keeps its control and goes back to an int
		if (KindOf(volumeWas) == Kind::Int && Count(a_original, volumeLine) == 1) {
			auto asFloat = a_original;
			asFloat.replace(asFloat.find(volumeLine), volumeLine.size(), volumeLine + ".0");
			WriteAll(file, asFloat);
			Model model;
			Check(model.Load(work), "the model loads a float in an int key");
			auto* row = model.Find("voice.pcvolume");
			Check(row && KindOf(row->saved) == Kind::Float && !row->Dirty(), "the float loads as it is and is not dirty");
			if (row) {
				Check(!haveSchema || row->control == Control::Percent, "it keeps the control the schema gives it");
				Check(row->AtDefault(), "60.0 counts as the default 60");
				const auto index = static_cast<std::size_t>(row - model.Rows().data());
				model.ResetToDefault({ index });
				Check(row->Dirty() && KindOf(row->edit) == Kind::Int, "a reset asks for the int");
				Check(model.Commit({ index }) && ReadAll(file) == a_original, "and writing it restores the shipped file");
			}
		}

		// after a commit, rows show what was changed outside in the meantime
		{
			WriteAll(file, a_original);
			Model model;
			Check(model.Load(work), "the model loads");
			auto* volume = model.Find("voice.pcvolume");
			auto* partner = model.Find("voice.partnervolume");
			const std::string partnerLine = "\npartnervolume = 60";
			if (volume && partner && Count(a_original, partnerLine) == 1) {
				auto outside = a_original;
				outside.replace(outside.find(partnerLine), partnerLine.size(), "\npartnervolume = 61");
				WriteAll(file, outside);  // a hand edit while the menu holds its rows
				volume->edit = std::int64_t{ 12 };
				Check(model.Commit({ static_cast<std::size_t>(volume - model.Rows().data()) }), "a commit after an outside edit succeeds");
				Check(partner->saved == Scalar{ std::int64_t{ 61 } } && !partner->Dirty(), "the row of the outside edit shows it without a refresh");
				Check(ReadAll(file).find("\npartnervolume = 61") != std::string::npos, "and the outside edit is still on disk");
			}
		}

		// "add" on a key someone added by hand meanwhile adopts their value
		if (Count(a_original, volumeLine) == 1) {
			auto       lines = Lines(a_original);
			const auto line = shippedVolume->line;
			lines.erase(lines.begin() + static_cast<std::ptrdiff_t>(line - 1));
			std::string without;
			for (std::size_t i = 0; i < lines.size(); ++i) {
				without += lines[i];
				if (i + 1 < lines.size()) {
					without += '\n';
				}
			}
			WriteAll(file, without);
			Model model;
			Check(model.Load(work), "the model loads a file with a key missing");
			auto* row = model.Find("voice.pcvolume");
			Check(row && !row->inFile, "the key is shown as missing");
			if (row) {
				auto byHand = a_original;
				byHand.replace(byHand.find(volumeLine), volumeLine.size(), "\npcvolume = 5");
				WriteAll(file, byHand);  // added by hand, at another value, while the menu is open
				const auto index = static_cast<std::size_t>(row - model.Rows().data());
				Check(model.Commit({ index }, true), "an add on a key that appeared meanwhile succeeds");
				Check(model.Writes() == 0 && ReadAll(file) == byHand, "it writes nothing over the value added by hand");
				Check(row->inFile && row->saved == Scalar{ std::int64_t{ 5 } } && !row->Dirty(), "and the row adopts that value");
			}
		}
		fs::remove_all(work, ec);
	}
}

namespace
{
	// The label engine against the Papyrus ladders it replaced
	// (SLOVE_Hentairim_Tags before 0.7.10, both variants).
	void TestLabels()
	{
		using Labels::Kind;
		const auto set = [](std::initializer_list<std::string_view> a_tags) {
			Labels::TagSet tags;
			for (const auto tag : a_tags) {
				tags.Add(tag);
			}
			return tags;
		};
		const auto label = [](const Labels::TagSet& a_tags, Kind a_kind, int a_stage, int a_position, bool a_asl = false) {
			return Labels::Label(a_tags, a_kind, a_stage, a_position, a_asl);
		};

		const Labels::TagSet none;
		Check(label(none, Kind::Stimulation, 1, 0) == "LDI", "no tag: stimulation is lead-in");
		Check(label(none, Kind::PenisAction, 1, 1) == "LDI", "no tag: penis action is lead-in");
		Check(label(none, Kind::Oral, 1, 0) == "LDI", "no tag: oral is lead-in");
		Check(label(none, Kind::Penetration, 1, 0) == "LDI", "no tag: penetration is lead-in");
		Check(label(none, Kind::Ending, 1, 0) == "LDI", "no tag: ending is lead-in");
		Check(label(none, Kind::SFX, 1, 0).empty(), "no tag: no SFX tag");

		// <stage><letter><code>, letters A-E for positions 0-4
		const auto pen = set({ "3ASVP", "3BSDV", "3CFBJ", "3DSST", "3EENO" });
		Check(label(pen, Kind::Penetration, 3, 0) == "SVP", "3ASVP is position 0's penetration");
		Check(label(pen, Kind::Penetration, 3, 1) == "LDI", "3ASVP is not position 1's");
		Check(label(pen, Kind::Penetration, 2, 0) == "LDI", "3ASVP is not stage 2's");
		Check(label(pen, Kind::PenisAction, 3, 1) == "SDV", "letter B is position 1");
		Check(label(pen, Kind::Oral, 3, 2) == "FBJ", "letter C is position 2");
		Check(label(pen, Kind::Stimulation, 3, 3) == "SST", "letter D is position 3");
		Check(label(pen, Kind::Ending, 3, 4) == "ENO", "letter E is position 4");
		Check(label(set({ "12ASAP" }), Kind::Penetration, 12, 0) == "SAP", "a two-digit stage");
		Check(label(set({ "3asvp" }), Kind::Penetration, 3, 0) == "SVP", "tags match ignoring case");
		// past E there is no letter, as the Papyrus string had none
		Check(label(set({ "3SVP" }), Kind::Penetration, 3, 5) == "SVP", "position 5 has no letter");
		Check(label(set({ "3SVP" }), Kind::Penetration, 3, -1) == "SVP", "a negative position has no letter");
		Check(label(set({ "3SVP" }), Kind::Penetration, 3, 0) == "LDI", "position 0 needs its letter");

		// precedence
		Check(label(set({ "1ASVP", "1ASDP" }), Kind::Penetration, 1, 0) == "SDP", "double-pen outranks its vaginal part");
		Check(label(set({ "1ASVP", "1AFCG" }), Kind::Penetration, 1, 0) == "FCG", "cowgirl outranks straight vaginal");
		Check(label(set({ "1AFVP", "1ASAP" }), Kind::Penetration, 1, 0) == "SAP", "slow anal before fast vaginal");
		Check(label(set({ "1AKIS", "1ACUN" }), Kind::Oral, 1, 0) == "CUN", "cunnilingus outranks kissing");
		Check(label(set({ "1AKIS", "1ASBJ" }), Kind::Oral, 1, 0) == "SBJ", "a blowjob outranks kissing");
		Check(label(set({ "1ACUN", "1ARIM" }), Kind::Oral, 1, 0) == "RIM", "a rimjob outranks everything oral");
		Check(label(set({ "1AENI", "1AENO" }), Kind::Ending, 1, 0) == "ENO", "outside before inside");
		Check(label(set({ "1BFFJ", "1BSMF" }), Kind::PenisAction, 1, 1) == "SMF", "a slow motion before a fast footjob");
		Check(label(set({ "2SS", "2FC" }), Kind::SFX, 2, 0) == "FC", "claps before slushes");
		Check(label(set({ "2NA" }), Kind::SFX, 2, 3) == "NA", "the SFX tag is scene-wide");

		// P+ reads no scene-wide ASL code
		const auto asl = set({ "4SV", "5FB", "6EN", "7DP", "8SR", "9LI", "10FA" });
		Check(label(asl, Kind::Penetration, 4, 0) == "LDI", "P+: no ASL fallback");
		Check(label(asl, Kind::Ending, 6, 0) == "LDI", "P+: no ASL ending");

		// classic: the ASL fallback layer, receiver = A, givers = B+
		Check(label(asl, Kind::Penetration, 4, 0, true) == "SVP", "ASL SV: the receiver is penetrated");
		Check(label(asl, Kind::Penetration, 4, 1, true) == "LDI", "ASL SV: a giver is not");
		Check(label(asl, Kind::PenisAction, 4, 1, true) == "SDV", "ASL SV: a giver delivers");
		Check(label(asl, Kind::PenisAction, 4, 0, true) == "LDI", "ASL SV: the receiver does not");
		Check(label(asl, Kind::PenisAction, 4, -1, true) == "SDV", "ASL: any position but 0 gives");
		Check(label(asl, Kind::Oral, 5, 0, true) == "FBJ", "ASL FB: the receiver's mouth");
		Check(label(asl, Kind::PenisAction, 5, 1, true) == "FMF", "ASL FB: a giver's fast motion");
		Check(label(asl, Kind::Ending, 6, 3, true) == "ENI", "ASL EN: every position ends inside");
		Check(label(asl, Kind::Penetration, 7, 0, true) == "SDP", "ASL DP: slow double-pen");
		Check(label(asl, Kind::Penetration, 8, 0, true) == "SVP", "ASL SR: vaginal");
		Check(label(asl, Kind::Oral, 8, 0, true) == "SBJ", "ASL SR: and a blowjob");
		Check(label(asl, Kind::Penetration, 9, 0, true) == "LDI", "ASL LI: lead-in");
		Check(label(asl, Kind::Penetration, 10, 0, true) == "FAP", "ASL FA: fast anal");
		Check(label(asl, Kind::Stimulation, 4, 0, true) == "LDI", "ASL has no stimulation code");
		Check(label(set({ "4SV", "4ASAP" }), Kind::Penetration, 4, 0, true) == "SAP", "a per-position code outranks ASL");
		Check(label(set({ "4LI", "4SV" }), Kind::Penetration, 4, 0, true) == "LDI", "ASL LI is checked first");

		const auto all = Labels::Labels(pen, Kind::Penetration, 3, 2, false);
		Check(all.size() == 2 && all[0] == "SVP" && all[1] == "LDI", "one kind for every position");
		Check(Labels::Labels(pen, Kind::Penetration, 3, 0, false).empty(), "no positions, no labels");
	}

	// The turn detector against the Papyrus PPAThrustStep it replaced.
	void TestThrust()
	{
		using Beat = ThrustDetector::Beat;
		const float turn = 1.0f;

		ThrustDetector detector;
		Check(detector.Step(2.0f, 0.0, turn).beat == Beat::None, "the first sample only primes");
		Check(detector.Step(5.0f, 0.2, turn).beat == Beat::None, "going in is no beat");
		Check(detector.Step(8.0f, 0.4, turn).beat == Beat::None, "still going in");
		Check(detector.Step(7.5f, 0.5, turn).beat == Beat::None, "jitter under the hysteresis is no turn");
		auto impact = detector.Step(6.9f, 0.6, turn);
		Check(impact.beat == Beat::Impact, "coming back by the hysteresis is the impact");
		Check(std::abs(impact.timeToThrust - 0.4f) < 1e-4f, "the inward stroke took trough to peak", std::to_string(impact.timeToThrust));
		Check(std::abs(impact.stroke - 6.0f) < 1e-4f, "the stroke is peak minus trough", std::to_string(impact.stroke));
		Check(detector.Step(3.0f, 0.8, turn).beat == Beat::None, "pulling out is no beat");
		auto reentry = detector.Step(4.1f, 1.0, turn);
		Check(reentry.beat == Beat::Reentry, "heading back in by the hysteresis is the re-entry");
		Check(std::abs(reentry.timeToThrust - 0.4f) < 1e-4f, "the re-entry carries the last stroke's time");

		// a shallow wobble turns without a stroke to sound
		ThrustDetector shallow;
		shallow.Step(5.0f, 0.0, turn);
		shallow.Step(5.5f, 0.1, turn);
		Check(shallow.Step(4.4f, 0.2, turn).beat == Beat::None, "a turn after a stroke under the hysteresis is silent");

		detector.Reset();
		Check(detector.Step(9.0f, 2.0, turn).beat == Beat::None, "after a reset the first sample primes again");
		Check(detector.Step(7.9f, 2.1, turn).beat == Beat::None, "and a primed peak has no stroke behind it");

		// the watch: which depth it reads, and how often it may beat
		const std::optional<float> absent;
		ThrustWatch deepest{ turn };
		deepest.Feed(absent, 2.0f, 0.0);
		deepest.Feed(absent, 8.0f, 0.3);
		Check(deepest.Feed(absent, 6.5f, 0.5).beat == Beat::Impact, "a giver PPA never lists reads the receiver's deepest");

		ThrustWatch own{ turn };
		own.Feed(absent, 2.0f, 0.0);
		own.Feed(absent, 8.0f, 0.3);
		// PPA lists the giver from here on, at a depth far from the deepest's: the
		// switch must not read as a stroke
		Check(own.Feed(5.0f, 8.0f, 0.4).beat == Beat::None, "latching onto the giver's own depth is no beat");
		own.Feed(7.0f, 8.0f, 0.6);
		// a frame without the giver: another partner's 1.0 must not count as a pull-out
		Check(own.Feed(absent, 1.0f, 0.7).beat == Beat::None, "a frame without the giver is held, not read as the deepest");
		Check(std::abs(own.LastDepth() - 7.0f) < 1e-4f, "a held frame leaves the last depth as it was");
		Check(own.Feed(5.9f, 9.0f, 0.8).beat == Beat::Impact, "the giver's own turn is the impact");

		ThrustWatch gap{ turn };
		gap.Feed(absent, 2.0f, 0.0);
		gap.Feed(absent, 8.0f, 0.3);
		Check(gap.Feed(absent, 6.9f, 0.35).beat == Beat::Impact, "the first beat goes out");
		gap.Feed(absent, 3.0f, 0.38);
		Check(gap.Feed(absent, 4.5f, 0.40).beat == Beat::None, "a beat within the minimum gap is dropped");
		gap.Feed(absent, 9.0f, 0.6);
		Check(gap.Feed(absent, 7.5f, 0.7).beat == Beat::Impact, "the next beat past the gap goes out");

		own.Reset();
		Check(own.Feed(absent, 4.0f, 1.0).beat == Beat::None, "after the receiver ends the watch starts over");
	}

	// ---------- procedural stripping (core/Strip.h) ----------

	// One vertex in the engine's layout for a skinned shape without colours:
	// position (16 bytes), uv (4), normal (4), tangent (4), then 4 half weights
	// and 4 byte bone indices at offset 28. 40 bytes.
	constexpr std::uint32_t kStripStride = 40;
	constexpr std::int32_t  kStripSkinAt = 28;

	std::uint16_t Half(float a_value)
	{
		// the few values the tests use
		if (a_value == 0.0f) {
			return 0x0000;
		}
		if (a_value == 1.0f) {
			return 0x3C00;
		}
		if (a_value == 0.5f) {
			return 0x3800;
		}
		if (a_value == 0.25f) {
			return 0x3400;
		}
		return 0x2A66;  // 0.05 (0.049988)
	}

	void PutVertex(std::vector<std::uint8_t>& a_buffer, Strip::Vec3 a_at, std::uint8_t a_bone, float a_weight,
		std::uint8_t a_bone2 = 0, float a_weight2 = 0.0f)
	{
		const auto at = a_buffer.size();
		a_buffer.resize(at + kStripStride, 0);
		std::memcpy(a_buffer.data() + at, &a_at, sizeof(a_at));
		const std::uint16_t halves[4] = { Half(a_weight), Half(a_weight2), 0, 0 };
		const std::uint8_t  bones[4] = { a_bone, a_bone2, 0, 0 };
		std::memcpy(a_buffer.data() + at + kStripSkinAt, halves, sizeof(halves));
		std::memcpy(a_buffer.data() + at + kStripSkinAt + sizeof(halves), bones, sizeof(bones));
	}

	Strip::ShapeView StripShape(const std::vector<std::uint8_t>& a_buffer, const std::vector<std::uint8_t>& a_boneZones)
	{
		Strip::ShapeView shape;
		shape.vertices = a_buffer.data();
		shape.count = static_cast<std::uint32_t>(a_buffer.size() / kStripStride);
		shape.stride = kStripStride;
		shape.skinOffset = kStripSkinAt;
		shape.boneZones = a_boneZones;
		return shape;
	}

	void TestStrip()
	{
		using namespace Strip;

		// bone names, as the bodies spell them
		Check(BoneZones("NPC L Pussy02") == kVagina, "a labia bone is the vagina zone");
		Check(BoneZones("VaginaB1") == kVagina && BoneZones("Clitoral1") == kVagina && BoneZones("Vagina_L 1") == kVagina,
			"the vagina bones of every body");
		Check(BoneZones("NPC LB Anus2") == kAnus && BoneZones("Anus_Top_L 1") == kAnus, "anus bones");
		Check(BoneZones("NPC GenitalsBase [GenBase]") == kPenis, "the genital base is the penis zone, not the shaft");
		Check(BoneZones("NPC Genitals02 [Gen02]") == kPenis, "the second genital bone still lies at the body");
		Check(BoneZones("NPC Genitals03 [Gen03]") == (kPenis | kShaftBone), "from the third bone on it is the shaft");
		Check(BoneZones("npc genitals05 [gen05]") == (kPenis | kShaftBone), "names compare without case");
		Check(BoneZones("L Breast02") == kBreasts && BoneZones("NPC R Breast") == kBreasts, "breast bones");
		Check(BoneZones("CME BreastMagic L") == 0, "the spell-casting node on the chest is not a breast bone");
		Check(BoneZones("tong1 3") == kTongueBone, "a tongue chain bone marks a tongue");
		Check(BoneZones("NPC Head [Head]") == 0, "the head bone is no zone: the mouth has no bones");
		Check(BoneZones("NPC Pelvis [Pelv]") == 0 && BoneZones("NPC L Thigh [LThg]") == 0, "the pelvis and a thigh are no zone");

		// what stays on by its keyword or its flag
		Check(IsStayOnKeyword("SexLabNoStrip") && IsStayOnKeyword("SexlabNoStrip") && IsStayOnKeyword("OStimNoStrip") &&
				  IsStayOnKeyword("SPH_NoStrip"),
			"NoStrip anywhere in a keyword keeps the item on, whoever defined it");
		Check(IsStayOnKeyword("zad_Lockable") && IsStayOnKeyword("zad_InventoryDevice") && IsStayOnKeyword("zad_QuestItem"),
			"Devious Devices stay on");
		Check(!IsStayOnKeyword("ArmorCuirass") && !IsStayOnKeyword("SexLabAlwaysStrip") && !IsStayOnKeyword("zad_DeviousBelt") &&
				  !IsStayOnKeyword(""),
			"any other keyword does not");
		const auto slot = [](int a_number) { return 1u << (a_number - 30); };
		Check(IsDecoration(false, slot(56)) && IsDecoration(false, slot(61)) && IsDecoration(false, slot(44)),
			"non-playable in a mod-added slot is a decoration (pubic hair, fluids)");
		Check(!IsDecoration(false, slot(32)) && !IsDecoration(false, slot(30) | slot(31)) && !IsDecoration(false, slot(43)),
			"non-playable in a clothing slot is what an NPC wears (Dremora mail)");
		Check(!IsDecoration(false, slot(32) | slot(52)), "one clothing slot is enough to be clothing");
		Check(!IsDecoration(true, slot(52)) && !IsDecoration(true, slot(32)), "a playable item is never a decoration");
		Check(IsPubicHair("BG3 Pubes A", slot(47)) && IsPubicHair("TNG Pubic Hair Bikini Line Long", slot(52)), "wearable pubic hair is known by its name");
		Check(IsPubicHair("!UBE\\armor\\bg3_pubes\\pubes_A_1.nif", slot(47)), "or by its mesh, whatever language the name is in");
		Check(!IsPubicHair("Pubic Hair Print Dress", slot(32) | slot(52)), "a garment in a clothing slot is no hair, whatever its name");
		Check(!IsPubicHair("Lace Panties", slot(52)) && !IsPubicHair("Public Servant's Sash", slot(49)) && !IsPubicHair("", slot(52)), "any other item is no hair");

		Check(HalfToFloat(0x3C00) == 1.0f && HalfToFloat(0x3800) == 0.5f && HalfToFloat(0x0000) == 0.0f, "half floats decode");
		Check(std::abs(HalfToFloat(0x2A66) - 0.05f) < 0.001f, "a small half float decodes");
		Check(HalfToFloat(0x0001) > 0.0f && HalfToFloat(0x0001) < 1e-6f, "a subnormal half float decodes");

		// bones: 0 pelvis, 1 labia, 2 anus, 3 shaft, 4 breast
		const std::vector<std::uint8_t> zones{ 0, kVagina, kAnus, static_cast<std::uint8_t>(kPenis | kShaftBone), kBreasts };
		const Vec3                      away{ 0.0f, 0.0f, 60.0f };

		// weights: enough vertices on a zone's bone cover it, however far from the probe
		{
			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 4; ++i) {
				PutVertex(buffer, away, 1, 0.5f, 0, 0.5f);
			}
			PutVertex(buffer, away, 2, 1.0f);  // one stray anus vertex
			Counts counts;
			Count(StripShape(buffer, zones), 3.0f, counts);
			Check(counts.weighted[0] == 4 && counts.weighted[1] == 1, "vertices are counted per zone by their bones");
			Check(Covered(counts) == kVagina, "four weighted vertices cover a zone, one does not");
			Check(!IsShaft(counts), "no shaft weights, no schlong");
		}
		// a weight under the threshold is the faint edge of a copied weight
		{
			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 8; ++i) {
				PutVertex(buffer, away, 0, 1.0f, 1, 0.05f);
			}
			Counts counts;
			Count(StripShape(buffer, zones), 3.0f, counts);
			Check(Covered(counts) == 0, "a weight under the threshold does not count");
		}
		// the second weight of a vertex counts like the first
		{
			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 4; ++i) {
				PutVertex(buffer, away, 0, 0.5f, 4, 0.5f);
			}
			Counts counts;
			Count(StripShape(buffer, zones), 3.0f, counts);
			Check(Covered(counts) == kBreasts, "any of a vertex's weights can place it in a zone");
		}
		// shaft weights mark a schlong
		{
			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 6; ++i) {
				PutVertex(buffer, away, 3, 1.0f);
			}
			Counts counts;
			Count(StripShape(buffer, zones), 3.0f, counts);
			Check(IsShaft(counts), "a shape weighted to the shaft bones is a schlong or a strap-on");
		}
		// a bone index past the list is ignored, not read
		{
			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 4; ++i) {
				PutVertex(buffer, away, 200, 1.0f);
			}
			Counts counts;
			Count(StripShape(buffer, zones), 3.0f, counts);
			Check(Covered(counts) == 0, "a bone index outside the skin's list counts for nothing");
		}

		// reach: a pelvis-only mesh is placed by where it lies on the pelvis
		{
			const std::vector<std::uint8_t> pelvisOnly{ 0 };
			Xform                           bind;  // skin space is 10 units above pelvis space
			bind.t = { 0.0f, 0.0f, -10.0f };

			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 4; ++i) {
				// the vaginal probe is (0.07, -1.37, -3.34) on the pelvis: 1 unit in front of it
				PutVertex(buffer, { 0.07f, -0.37f, 6.66f }, 0, 1.0f);
			}
			auto shape = StripShape(buffer, pelvisOnly);
			shape.pelvis = &bind;

			Counts within;
			Count(shape, 3.0f, within);
			Check((Covered(within) & kVagina) != 0, "vertices within reach of the opening cover it");
			Check((Covered(within) & kBreasts) == 0, "a zone on another anchor is not judged from the pelvis");

			Counts tight;
			Count(shape, 0.5f, tight);
			Check(Covered(tight) == 0, "a shorter reach leaves the same vertices out");

			Counts weightsOnly;
			Count(shape, 0.0f, weightsOnly);
			Check(Covered(weightsOnly) == 0, "reach 0 is bone weights only");

			shape.pelvis = nullptr;
			Counts unanchored;
			Count(shape, 3.0f, unanchored);
			Check(Covered(unanchored) == 0, "a shape not skinned to the anchor bone cannot be placed");
		}
		// the bind's scale and rotation are applied (a mesh modelled in another space)
		{
			const std::vector<std::uint8_t> pelvisOnly{ 0 };
			Xform                           bind;  // quarter turn about z, half scale: (x, y, z) -> (-y, x, z) / 2
			bind.rot[0][0] = 0.0f;
			bind.rot[0][1] = -1.0f;
			bind.rot[1][0] = 1.0f;
			bind.rot[1][1] = 0.0f;
			bind.scale = 0.5f;
			std::vector<std::uint8_t> buffer;
			for (int i = 0; i < 4; ++i) {
				// lands on the anus probe (0, -4.95, -1.17)
				PutVertex(buffer, { -9.9f, 0.0f, -2.34f }, 0, 1.0f);
			}
			auto shape = StripShape(buffer, pelvisOnly);
			shape.pelvis = &bind;
			Counts counts;
			Count(shape, 0.5f, counts);
			Check(Covered(counts) == kAnus, "the bind transform places a vertex on the anchor bone");
		}
		// the chest reaches one and a half times as far
		{
			const std::vector<std::uint8_t> spineOnly{ 0 };
			const Xform                     bind;
			std::vector<std::uint8_t>       buffer;
			for (int i = 0; i < 4; ++i) {
				PutVertex(buffer, { 5.45f, 7.83f, 6.54f + 4.0f }, 0, 1.0f);  // 4 units above a breast probe
			}
			auto shape = StripShape(buffer, spineOnly);
			shape.spine2 = &bind;
			Counts counts;
			Count(shape, 3.0f, counts);
			Check(Covered(counts) == kBreasts, "the chest zone uses a wider reach");
		}
		// the mouth: placed on the head bone only; a tongue lying in it is a tongue
		{
			const std::vector<std::uint8_t> headAndTongue{ 0, kTongueBone };
			const Xform                     bind;
			std::vector<std::uint8_t>       mask;
			std::vector<std::uint8_t>       tongue;
			for (int i = 0; i < 4; ++i) {
				PutVertex(mask, { 0.0f, 10.3f, -3.9f }, 0, 1.0f);  // 1.5 units in front of the teeth
				PutVertex(tongue, { 0.0f, 9.0f, -4.2f }, 1, 1.0f);
			}
			auto shape = StripShape(mask, headAndTongue);
			shape.head = &bind;
			Counts counts;
			Count(shape, 3.0f, counts);
			Check(Covered(counts) == kMouth && !IsTongue(counts), "a mask in front of the mouth covers it");

			auto lolling = StripShape(tongue, headAndTongue);
			lolling.head = &bind;
			Counts tongueCounts;
			Count(lolling, 3.0f, tongueCounts);
			Check((Covered(tongueCounts) & kMouth) != 0 && IsTongue(tongueCounts), "a tongue lies in the mouth and is known as a tongue");

			std::vector<std::uint8_t> brow;
			for (int i = 0; i < 4; ++i) {
				PutVertex(brow, { 0.0f, 9.0f, 3.0f }, 0, 1.0f);  // a circlet on the forehead
			}
			auto circlet = StripShape(brow, headAndTongue);
			circlet.head = &bind;
			Counts browCounts;
			Count(circlet, 3.0f, browCounts);
			Check(Covered(browCounts) == 0, "what sits on the forehead does not cover the mouth");
		}
		// broken input is counted as nothing
		{
			Counts counts;
			Count(ShapeView{}, 3.0f, counts);
			std::vector<std::uint8_t> buffer(8, 0);
			ShapeView                 shortVertex;
			shortVertex.vertices = buffer.data();
			shortVertex.count = 1;
			shortVertex.stride = 8;
			Count(shortVertex, 3.0f, counts);
			Check(Covered(counts) == 0, "an empty or malformed shape covers nothing");
		}
	}
}

	void TestI18n(const fs::path& a_dir)
	{
		using Pairs = std::vector<std::pair<std::string, std::string>>;
		Pairs       values;
		std::string error;

		// the flat JSON reader: objects of strings, the shape both a dictionary and
		// userConfigs.json have
		Check(I18n::ParseFlatJson(R"({"a":"b","$name":"Test"})", values, error), "a flat object parses", error);
		Check(values.size() == 2 && values[0].first == "a" && values[0].second == "b", "a flat object keeps its pairs");
		Check(I18n::ParseFlatJson("\xEF\xBB\xBF{\"a\":\"b\"}", values, error), "a UTF-8 BOM is tolerated", error);
		Check(values.size() == 1 && values[0].second == "b", "a BOM does not become part of a key");
		Check(I18n::ParseFlatJson(R"({"k":"a\"b\\c\nd"})", values, error), "escapes parse", error);
		Check(values.size() == 1 && values[0].second == "a\"b\\c\nd", "escapes decode");
		Check(I18n::ParseFlatJson(R"({"k":"\u4e2d\u6587"})", values, error), "a \\u escape parses", error);
		Check(values.size() == 1 && values[0].second == "\xE4\xB8\xAD\xE6\x96\x87", "a \\u escape becomes UTF-8");
		Check(I18n::ParseFlatJson(R"({"k":"\uD83D\uDE00"})", values, error), "a surrogate pair parses", error);
		Check(values.size() == 1 && values[0].second == "\xF0\x9F\x98\x80", "a surrogate pair becomes UTF-8");
		Check(!I18n::ParseFlatJson(R"({"a":1})", values, error) && !error.empty(), "a non-string value is rejected");
		Check(!I18n::ParseFlatJson(R"({"a":"b",})", values, error) && !error.empty(), "a trailing comma is rejected");
		Check(!I18n::ParseFlatJson("[]", values, error) && !error.empty(), "an array is not a flat object");

		Check(I18n::GameLanguageCode("CHINESE") == "zh", "CHINESE maps to zh");
		Check(I18n::GameLanguageCode(" Taiwanese ") == "zh_TW", "TAIWANESE maps to zh_TW");
		Check(I18n::GameLanguageCode("Klingon").empty(), "an unknown game language maps to nothing");

		const auto      work = fs::temp_directory_path() / "slove-core-tests-i18n";
		std::error_code ec;
		fs::remove_all(work, ec);
		fs::create_directories(work / "lang", ec);
		WriteAll(work / "SKSEMenuFramework.ini", "[Fonts]\r\nEnableChinese = true\r\nEnablePolish = false\r\n");
		Check(I18n::ReadFrameworkLanguage(work / "SKSEMenuFramework.ini") == "zh", "the framework's glyph language maps to a language code");
		WriteAll(work / "SKSEMenuFramework.ini", "[Fonts]\r\nEnableChinese = true\r\nEnableJapanese = true\r\n");
		Check(I18n::ReadFrameworkLanguage(work / "SKSEMenuFramework.ini").empty(), "a custom multi-glyph selection names no single language");
		WriteAll(work / "SKSEMenuFramework.ini", "[Fonts]\r\nEnableChinese = false\r\n");
		Check(I18n::ReadFrameworkLanguage(work / "SKSEMenuFramework.ini").empty(), "the default glyph language names none");
		WriteAll(work / "lang" / "template.json", R"({"Hello":"","$name":"template"})");
		WriteAll(work / "lang" / "zh_CN.json",
			R"({"$name":"\u7B80\u4F53\u4E2D\u6587","Hello":"\u4F60\u597D","Hi {}":"\u4F60\u597D {}","Bad {}":"\u574F {}{}","Empty":"","Open":"\u6253\u5F00\uFF08\u901A\u7528\uFF09"})");
		WriteAll(work / "lang" / "bad.json", "{ not json }");

		I18n::ResetForTests();
		I18n::Initialize(work, "zh");
		Check(I18n::LanguageCode() == "zh_CN", "auto follows the resolved language and its region variant", I18n::LanguageCode());
		Check(I18n::LanguageName() == "\xE7\xAE\x80\xE4\xBD\x93\xE4\xB8\xAD\xE6\x96\x87", "a language names itself with $name");
		Check(std::string{ I18n::Tr("Hello") } == "\xE4\xBD\xA0\xE5\xA5\xBD", "a key is translated");
		Check(std::string{ I18n::Tr("Missing") } == "Missing", "a missing key falls back to English");
		Check(std::string{ I18n::Tr("Empty") } == "Empty", "an empty translation falls back to English");
		Check(std::string{ I18n::Tr("Open") } == "\xE6\x89\x93\xE5\xBC\x80\xEF\xBC\x88\xE9\x80\x9A\xE7\x94\xA8\xEF\xBC\x89", "the plain key still works");
		Check(I18n::FmtTr("Hi {}", 3) == "\xE4\xBD\xA0\xE5\xA5\xBD 3", "FmtTr formats a translation");
		Check(I18n::FmtTr("Bad {}", 7) == "Bad 7", "a translation with other placeholders is ignored");
		Check(I18n::FmtTr("Your resolve weakens... ({}%)", 75) == "Your resolve weakens... (75%)", "FmtTr handles a literal percent next to a placeholder");
		Check(!I18n::LoadError().empty() && I18n::LoadError().find("bad.json") != std::string::npos, "a broken dictionary is reported");
		Check(I18n::Languages().size() == 2, "template.json is not a language and the broken file is skipped", std::to_string(I18n::Languages().size()));

		// auto: the framework's language, then the game's, then English
		I18n::Initialize(work, "ko", "zh");
		Check(I18n::LanguageCode() == "zh_CN", "auto falls through to the game language when the framework's has no dictionary", I18n::LanguageCode());
		I18n::Initialize(work, "", "zh");
		Check(I18n::LanguageCode() == "zh_CN", "auto follows the game language when the framework names none", I18n::LanguageCode());
		I18n::Initialize(work, "ko", "fr");
		Check(I18n::LanguageCode() == "en", "auto falls back to English when neither language has a dictionary", I18n::LanguageCode());
		I18n::Initialize(work, "zh");

		// language switching and the JSON config: written, read back, and auto means
		// "no locale key", not an empty string
		Check(I18n::SetLanguage("en"), "English can be selected");
		Check(I18n::LanguageCode() == "en" && std::string{ I18n::Tr("Hello") } == "Hello", "English shows the English key");
		Check(fs::exists(work / "userConfigs.json"), "a choice creates userConfigs.json");
		Check(I18n::Preference() == "en", "the choice reads back from memory");
		{
			const auto text = ReadAll(work / "userConfigs.json");
			Check(text.find("\"locale\": \"en\"") != std::string::npos, "the choice is in the file", text);
		}
		Check(I18n::SetLanguage("auto"), "auto can be selected");
		Check(I18n::LanguageCode() == "zh_CN", "auto resolves to the game language again");
		Check(!fs::exists(work / "userConfigs.json"), "auto deletes the key and leaves no empty file");
		Check(I18n::SetLanguage("zh-CN"), "a hyphenated code is matched");
		Check(I18n::Preference() == "zh_CN", "the saved code is the file's code, not the request's spelling");
		Check(I18n::SaveError().empty(), "a successful save leaves no error", I18n::SaveError());
		Check(!I18n::SetLanguage("fr"), "a language without a dictionary is refused");
		Check(I18n::LanguageCode() == "zh_CN", "a refused language leaves the previous one in effect");
		Check(!I18n::SaveError().empty(), "a refused language reports why");

		// a bad translation file replaces nothing; a new file appears on Reload
		WriteAll(work / "lang" / "fr.json", R"({"$name":"Fran\u00E7ais","Hello":"Bonjour"})");
		I18n::Reload();
		Check(I18n::Languages().size() == 3, "Reload picks up a new dictionary", std::to_string(I18n::Languages().size()));
		Check(I18n::SetLanguage("fr"), "the new language can be selected");
		Check(I18n::FmtTr("Hi {}", 1) == "Hi 1", "a missing translation in the new file falls back to English");
		I18n::ResetForTests();
		fs::remove_all(work, ec);

		// the shipped template is valid JSON with a value for no key yet
		const auto shippedTemplate = a_dir / "lang" / "template.json";
		if (fs::exists(shippedTemplate)) {
			Pairs templateValues;
			Check(I18n::ParseFlatJson(ReadAll(shippedTemplate), templateValues, error), "the shipped template parses", error);
			Check(templateValues.size() > 300, "the shipped template holds the menu keys", std::to_string(templateValues.size()));
			bool allEmpty = true;
			for (const auto& [key, value] : templateValues) {
				allEmpty = allEmpty && value.empty();
			}
			Check(allEmpty, "every template value is empty");
		}

		// the shipped configs.json is the read-only default layer; with no dictionary
		// for the game's language, auto falls back to English, not to a missing file
		I18n::Initialize(a_dir, "zh");
		Check(I18n::LanguageCode() == "en", "the shipped config defaults to auto and falls back to English");
		I18n::ResetForTests();
	}

int main(int argc, char** argv)
{
	if (argc < 2) {
		std::cout << "usage: core-tests <folder holding SLOVE.toml>\n";
		return 2;
	}
	const fs::path dir{ argv[1] };
	const auto     original = ReadAll(dir / "SLOVE.toml");
	if (original.empty()) {
		std::cout << "FAIL: cannot read " << (dir / "SLOVE.toml").string() << "\n";
		return 2;
	}

	TestLabels();
	TestThrust();
	TestStrip();
	TestLiterals();
	TestDocument(original);
	TestSchema(dir, original);
	TestModel(dir, original);
	TestRewrite(dir, original);
	TestI18n(dir);

	std::cout << g_checks << " checks, " << g_failures << " failed\n";
	return g_failures == 0 ? 0 : 1;
}
