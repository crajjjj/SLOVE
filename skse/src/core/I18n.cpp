#include "core/I18n.h"

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <fstream>
#include <iterator>
#include <memory>
#include <mutex>
#include <unordered_map>
#include <unordered_set>

#if defined(_WIN32)
#	include <windows.h>
#endif

namespace Core::I18n
{
	namespace
	{
		using Table = std::unordered_map<std::string, std::string>;

		struct State
		{
			std::mutex                                           mutex;
			std::filesystem::path                                dir;
			std::string                                          autoLanguage;
			std::string                                          autoFallback;
			std::vector<Language>                               languages{ Language{ "en", "English" } };
			std::unordered_map<std::string, std::shared_ptr<const Table>> tables;
			std::shared_ptr<const Table>                         current;
			std::vector<std::shared_ptr<const Table>>            graveyard;
			std::vector<std::vector<Language>>                   languageGraveyard;
			std::string                                          preference;
			std::string                                          effective = "en";
			std::string                                          saveError;
			std::string                                          loadError;
			std::unordered_set<std::string>                      interned;
			std::unordered_set<std::string>                      logged;
		};

		State& Get()
		{
			static State state;
			return state;
		}

		std::string Trim(std::string_view a_text)
		{
			std::size_t begin = 0;
			std::size_t end = a_text.size();
			while (begin < end && std::isspace(static_cast<unsigned char>(a_text[begin]))) {
				++begin;
			}
			while (end > begin && std::isspace(static_cast<unsigned char>(a_text[end - 1]))) {
				--end;
			}
			return std::string{ a_text.substr(begin, end - begin) };
		}

		std::string Lower(std::string_view a_text)
		{
			std::string out{ a_text };
			for (auto& c : out) {
				c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
			}
			return out;
		}

		// Language codes compare without case and with - and space read as _.
		std::string NormalizeCode(std::string_view a_text)
		{
			std::string out = Lower(Trim(a_text));
			for (auto& c : out) {
				if (c == '-' || c == ' ') {
					c = '_';
				}
			}
			return out;
		}

		bool EqualsNoCase(std::string_view a_lhs, std::string_view a_rhs)
		{
			return Lower(a_lhs) == Lower(a_rhs);
		}

		std::string PathUtf8(const std::filesystem::path& a_path)
		{
			const auto text = a_path.u8string();
			return std::string{ reinterpret_cast<const char*>(text.data()), text.size() };
		}

		void LogOnce(State& a_state, std::string_view a_message)
		{
			const std::string key{ a_message };
			if (!a_state.logged.insert(key).second) {
				return;
			}
#if defined(_WIN32)
			const std::string line = "SLOVE i18n: " + key + "\n";
			::OutputDebugStringA(line.c_str());
#endif
		}

		void AppendError(State& a_state, std::string a_message)
		{
			if (!a_state.loadError.empty()) {
				a_state.loadError += " ";
			}
			a_state.loadError += std::move(a_message);
		}

		bool ReadFile(const std::filesystem::path& a_file, std::string& a_out)
		{
			std::ifstream in{ a_file, std::ios::binary };
			if (!in) {
				return false;
			}
			a_out.assign(std::istreambuf_iterator<char>{ in }, std::istreambuf_iterator<char>{});
			return in.good() || in.eof();
		}

		// ---- a small JSON reader for one flat object of strings ----

		bool ParseString(std::string_view a_text, std::size_t& a_pos, std::string& a_out, std::string& a_error)
		{
			if (a_pos >= a_text.size() || a_text[a_pos] != '"') {
				a_error = "expected a string at byte " + std::to_string(a_pos);
				return false;
			}
			++a_pos;
			while (a_pos < a_text.size()) {
				const unsigned char c = static_cast<unsigned char>(a_text[a_pos++]);
				if (c == '"') {
					return true;
				}
				if (c == '\\') {
					if (a_pos >= a_text.size()) {
						a_error = "a backslash ends the file";
						return false;
					}
					const char escape = a_text[a_pos++];
					switch (escape) {
					case '"':
						a_out += '"';
						break;
					case '\\':
						a_out += '\\';
						break;
					case '/':
						a_out += '/';
						break;
					case 'b':
						a_out += '\b';
						break;
					case 'f':
						a_out += '\f';
						break;
					case 'n':
						a_out += '\n';
						break;
					case 'r':
						a_out += '\r';
						break;
					case 't':
						a_out += '\t';
						break;
					case 'u': {
						auto hex = [&](std::uint32_t& a_value) {
							if (a_pos + 4 > a_text.size()) {
								return false;
							}
							a_value = 0;
							for (int i = 0; i < 4; ++i) {
								const char h = a_text[a_pos++];
								a_value <<= 4;
								if (h >= '0' && h <= '9') {
									a_value += static_cast<std::uint32_t>(h - '0');
								} else if (h >= 'a' && h <= 'f') {
									a_value += static_cast<std::uint32_t>(h - 'a' + 10);
								} else if (h >= 'A' && h <= 'F') {
									a_value += static_cast<std::uint32_t>(h - 'A' + 10);
								} else {
									return false;
								}
							}
							return true;
						};
						std::uint32_t cp = 0;
						if (!hex(cp)) {
							a_error = "a broken \\u escape at byte " + std::to_string(a_pos);
							return false;
						}
						if (cp >= 0xD800 && cp <= 0xDBFF) {
							if (a_pos + 2 > a_text.size() || a_text[a_pos] != '\\' || a_text[a_pos + 1] != 'u') {
								a_error = "a UTF-16 high surrogate without its low half";
								return false;
							}
							a_pos += 2;
							std::uint32_t low = 0;
							if (!hex(low) || low < 0xDC00 || low > 0xDFFF) {
								a_error = "a broken UTF-16 surrogate pair";
								return false;
							}
							cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
						} else if (cp >= 0xDC00 && cp <= 0xDFFF) {
							a_error = "a UTF-16 low surrogate without its high half";
							return false;
						}
						if (cp == 0) {
							a_error = "a NUL character in a translation";
							return false;
						}
						if (cp < 0x80) {
							a_out += static_cast<char>(cp);
						} else if (cp < 0x800) {
							a_out += static_cast<char>(0xC0 | (cp >> 6));
							a_out += static_cast<char>(0x80 | (cp & 0x3F));
						} else if (cp < 0x10000) {
							a_out += static_cast<char>(0xE0 | (cp >> 12));
							a_out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
							a_out += static_cast<char>(0x80 | (cp & 0x3F));
						} else {
							a_out += static_cast<char>(0xF0 | (cp >> 18));
							a_out += static_cast<char>(0x80 | ((cp >> 12) & 0x3F));
							a_out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
							a_out += static_cast<char>(0x80 | (cp & 0x3F));
						}
						break;
					}
					default:
						a_error = std::string{ "unknown escape \\" } + escape + " at byte " + std::to_string(a_pos);
						return false;
					}
					continue;
				}
				if (c < 0x20) {
					a_error = "an unescaped control character at byte " + std::to_string(a_pos - 1);
					return false;
				}
				a_out += static_cast<char>(c);
			}
			a_error = "a string ends the file";
			return false;
		}

		void SkipSpace(std::string_view a_text, std::size_t& a_pos)
		{
			while (a_pos < a_text.size() && std::isspace(static_cast<unsigned char>(a_text[a_pos]))) {
				++a_pos;
			}
		}

		bool ParseFlatObject(std::string_view a_text, std::vector<std::pair<std::string, std::string>>& a_out, std::string& a_error)
		{
			std::size_t pos = 0;
			if (a_text.size() >= 3 && static_cast<unsigned char>(a_text[0]) == 0xEF && static_cast<unsigned char>(a_text[1]) == 0xBB &&
				static_cast<unsigned char>(a_text[2]) == 0xBF) {
				pos = 3;  // UTF-8 BOM, as Windows editors write it
			}
			SkipSpace(a_text, pos);
			if (pos >= a_text.size() || a_text[pos] != '{') {
				a_error = "expected { at byte " + std::to_string(pos);
				return false;
			}
			++pos;
			SkipSpace(a_text, pos);
			if (pos < a_text.size() && a_text[pos] == '}') {
				++pos;
			} else {
				while (true) {
					SkipSpace(a_text, pos);
					std::string key;
					if (!ParseString(a_text, pos, key, a_error)) {
						return false;
					}
					SkipSpace(a_text, pos);
					if (pos >= a_text.size() || a_text[pos] != ':') {
						a_error = "expected : at byte " + std::to_string(pos);
						return false;
					}
					++pos;
					SkipSpace(a_text, pos);
					std::string value;
					if (pos >= a_text.size() || a_text[pos] != '"') {
						a_error = "the value of '" + key + "' is not a string";
						return false;
					}
					if (!ParseString(a_text, pos, value, a_error)) {
						return false;
					}
					a_out.emplace_back(std::move(key), std::move(value));
					SkipSpace(a_text, pos);
					if (pos >= a_text.size()) {
						a_error = "the object ends early";
						return false;
					}
					if (a_text[pos] == ',') {
						++pos;
						continue;
					}
					if (a_text[pos] == '}') {
						++pos;
						break;
					}
					a_error = "expected , or } at byte " + std::to_string(pos);
					return false;
				}
			}
			SkipSpace(a_text, pos);
			if (pos != a_text.size()) {
				a_error = "text after the object at byte " + std::to_string(pos);
				return false;
			}
			return true;
		}

		std::string JsonQuote(std::string_view a_text)
		{
			std::string out{ '"' };
			for (const unsigned char c : a_text) {
				switch (c) {
				case '"':
					out += "\\\"";
					break;
				case '\\':
					out += "\\\\";
					break;
				case '\b':
					out += "\\b";
					break;
				case '\f':
					out += "\\f";
					break;
				case '\n':
					out += "\\n";
					break;
				case '\r':
					out += "\\r";
					break;
				case '\t':
					out += "\\t";
					break;
				default:
					if (c < 0x20) {
						constexpr char kHex[] = "0123456789abcdef";
						out += "\\u00";
						out += kHex[(c >> 4) & 0xF];
						out += kHex[c & 0xF];
					} else {
						out += static_cast<char>(c);
					}
					break;
				}
			}
			out += '"';
			return out;
		}

		std::string SerializeFlat(const std::vector<std::pair<std::string, std::string>>& a_values)
		{
			if (a_values.empty()) {
				return "{}\n";
			}
			std::string out = "{\n";
			for (std::size_t i = 0; i < a_values.size(); ++i) {
				out += "  ";
				out += JsonQuote(a_values[i].first);
				out += ": ";
				out += JsonQuote(a_values[i].second);
				out += i + 1 < a_values.size() ? ",\n" : "\n";
			}
			out += "}\n";
			return out;
		}

		// ---- language files ----

		bool MatchFile(const std::filesystem::path& a_path, std::string& a_code, std::string& a_name, Table& a_table, std::string& a_error)
		{
			const auto filename = a_path.filename().string();
			if (filename.size() < 6 || !EqualsNoCase(a_path.extension().string(), ".json")) {
				return false;
			}
			a_code = a_path.stem().string();
			if (a_code.empty() || EqualsNoCase(a_code, "template") || EqualsNoCase(a_code, "en")) {
				return false;  // English is built in; template.json is not a language
			}
			for (const char c : a_code) {
				if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '_' || c == '-')) {
					a_error = filename + ": a language code may hold only letters, digits, _ and -";
					return false;
				}
			}
			std::string text;
			if (!ReadFile(a_path, text)) {
				a_error = filename + ": cannot be read";
				return false;
			}
			std::vector<std::pair<std::string, std::string>> values;
			std::string                                      parseError;
			if (!ParseFlatObject(text, values, parseError)) {
				a_error = filename + ": " + parseError;
				return false;
			}
			a_table.clear();
			std::string name;
			for (auto& [key, value] : values) {
				if (key == "$name") {
					name = std::move(value);
				} else if (!key.empty() && key.front() == '$') {
					// reserved metadata; ignore
				} else {
					a_table.emplace(std::move(key), std::move(value));
				}
			}
			a_name = name.empty() ? a_code : name;
			return true;
		}

		std::string MatchLanguage(const std::vector<Language>& a_languages, std::string_view a_want)
		{
			const std::string want = NormalizeCode(a_want);
			if (want.empty()) {
				return {};
			}
			for (const auto& lang : a_languages) {
				if (NormalizeCode(lang.code) == want) {
					return lang.code;
				}
			}
			const auto base = want.substr(0, want.find('_'));
			if (base != want) {
				for (const auto& lang : a_languages) {
					if (NormalizeCode(lang.code) == base) {
						return lang.code;
					}
				}
			}
			for (const auto& lang : a_languages) {
				const std::string code = NormalizeCode(lang.code);
				if (code.size() > base.size() && code.compare(0, base.size(), base) == 0 && code[base.size()] == '_') {
					return lang.code;
				}
			}
			return {};
		}

		void ScanLocked(State& a_state)
		{
			a_state.languageGraveyard.push_back(std::move(a_state.languages));
			a_state.languages = { Language{ "en", "English" } };

			for (auto& entry : a_state.tables) {
				a_state.graveyard.push_back(std::move(entry.second));
			}
			a_state.tables.clear();
			if (a_state.current) {
				a_state.graveyard.push_back(std::move(a_state.current));
				a_state.current.reset();
			}
			a_state.loadError.clear();

			const auto langDir = a_state.dir / "lang";
			std::error_code ec;
			if (!std::filesystem::is_directory(langDir, ec)) {
				return;  // no lang folder: English only, a valid old install
			}
			std::vector<std::filesystem::path> files;
			for (std::filesystem::directory_iterator it{ langDir, ec }, end; !ec && it != end; it.increment(ec)) {
				if (it->is_regular_file(ec)) {
					files.push_back(it->path());
				}
			}
			if (ec) {
				AppendError(a_state, "lang: " + ec.message());
				return;
			}
			std::sort(files.begin(), files.end(), [](const auto& a_lhs, const auto& a_rhs) {
				return a_lhs.filename().string() < a_rhs.filename().string();
			});
			std::vector<std::pair<std::string, std::shared_ptr<const Table>>> loaded;
			for (const auto& file : files) {
				std::string code;
				std::string name;
				Table       table;
				std::string error;
				if (!MatchFile(file, code, name, table, error)) {
					if (!error.empty()) {
						AppendError(a_state, error);
					}
					continue;
				}
				const bool duplicate = std::any_of(loaded.begin(), loaded.end(), [&](const auto& item) {
					return EqualsNoCase(item.first, code);
				});
				if (duplicate) {
					AppendError(a_state, file.filename().string() + ": a second file for " + code);
					continue;
				}
				loaded.emplace_back(code, std::make_shared<const Table>(std::move(table)));
				a_state.languages.push_back(Language{ code, name });
			}
			std::sort(a_state.languages.begin() + 1, a_state.languages.end(), [](const auto& a_lhs, const auto& a_rhs) {
				return NormalizeCode(a_lhs.code) < NormalizeCode(a_rhs.code);
			});
			for (auto& [code, table] : loaded) {
				a_state.tables.emplace(code, std::move(table));
			}
		}

		bool ReadChoiceFile(const std::filesystem::path& a_file, std::string& a_locale, std::string& a_error)
		{
			std::error_code ec;
			if (!std::filesystem::exists(a_file, ec)) {
				return true;  // no user file, or no configs file: the default stays
			}
			std::string text;
			if (!ReadFile(a_file, text)) {
				a_error = PathUtf8(a_file.filename()) + ": cannot be read";
				return false;
			}
			std::vector<std::pair<std::string, std::string>> values;
			std::string                                      parseError;
			if (!ParseFlatObject(text, values, parseError)) {
				a_error = PathUtf8(a_file.filename()) + ": " + parseError;
				return false;
			}
			for (auto& [key, value] : values) {
				if (key == "locale") {
					a_locale = Trim(value);
				}
			}
			return true;
		}

		void ReadChoiceLocked(State& a_state)
		{
			std::string fallback;
			std::string error;
			ReadChoiceFile(a_state.dir / "configs.json", fallback, error);
			if (!error.empty()) {
				AppendError(a_state, error);
			}
			std::string locale = fallback;
			error.clear();
			ReadChoiceFile(a_state.dir / "userConfigs.json", locale, error);
			if (!error.empty()) {
				AppendError(a_state, error);
			}
			locale = Trim(locale);
			if (EqualsNoCase(locale, "auto")) {
				locale.clear();
			}
			a_state.preference = locale;
		}

		std::string ResolveAutoLocked(const State& a_state)
		{
			for (const auto& want : { std::string_view{ a_state.autoLanguage }, std::string_view{ a_state.autoFallback } }) {
				if (!want.empty()) {
					const auto match = MatchLanguage(a_state.languages, want);
					if (!match.empty()) {
						return match;
					}
				}
			}
			return "en";
		}

		void ApplyLocked(State& a_state, std::string_view a_code)
		{
			std::string code{ a_code };
			if (code.empty()) {
				code = "en";
			}
			if (EqualsNoCase(code, "en")) {
				if (a_state.current) {
					a_state.graveyard.push_back(std::move(a_state.current));
					a_state.current.reset();
				}
				a_state.effective = "en";
				return;
			}
			const auto it = a_state.tables.find(code);
			if (it == a_state.tables.end()) {
				a_state.effective = "en";
				return;
			}
			if (a_state.current != it->second) {
				if (a_state.current) {
					a_state.graveyard.push_back(std::move(a_state.current));
				}
				a_state.current = it->second;
			}
			a_state.effective = it->first;
		}

		const char* InternLocked(State& a_state, std::string_view a_key)
		{
			const auto inserted = a_state.interned.insert(std::string{ a_key });
			return inserted.first->c_str();
		}

		bool SamePlaceholders(std::string_view a_lhs, std::string_view a_rhs)
		{
			const auto signature = [](std::string_view a_text) {
				std::string out;
				for (std::size_t i = 0; i < a_text.size(); ++i) {
					if (a_text[i] == '{' && i + 1 < a_text.size() && a_text[i + 1] == '}') {
						out += "{}";
						++i;
					} else if (a_text[i] == '%' && i + 1 < a_text.size() && a_text[i + 1] == '%') {
						++i;  // a literal percent is not a placeholder
					} else if (a_text[i] == '%' && i + 1 < a_text.size() &&
							   (std::isalpha(static_cast<unsigned char>(a_text[i + 1])) || a_text[i + 1] == '%')) {
						out += '%';
						out += a_text[i + 1];
						++i;
					}
				}
				return out;
			};
			return signature(a_lhs) == signature(a_rhs);
		}

		bool WriteChoiceLocked(State& a_state)
		{
			const auto target = a_state.dir / "userConfigs.json";
			const auto temp = a_state.dir / "userConfigs.json.tmp";

			std::vector<std::pair<std::string, std::string>> values;
			std::string                                      error;
			std::error_code                                  ec;
			if (std::filesystem::exists(target, ec)) {
				std::string text;
				if (!ReadFile(target, text)) {
					a_state.saveError = PathUtf8(target) + ": cannot be read";
					return false;
				}
				std::string parseError;
				if (!ParseFlatObject(text, values, parseError)) {
					a_state.saveError = PathUtf8(target) + ": " + parseError + " - fix the file; the language was not saved";
					return false;
				}
			}

			const std::string locale = a_state.preference;
			auto              it = std::find_if(values.begin(), values.end(), [](const auto& item) { return item.first == "locale"; });
			if (locale.empty()) {
				if (it != values.end()) {
					values.erase(it);
				}
			} else if (it != values.end()) {
				it->second = locale;
			} else {
				values.emplace_back("locale", locale);
			}

			if (values.empty()) {
				std::filesystem::remove(target, ec);
				if (ec) {
					a_state.saveError = PathUtf8(target) + ": " + ec.message();
					return false;
				}
				if (std::filesystem::exists(target, ec)) {
					a_state.saveError = PathUtf8(target) + ": still there after deleting it";
					return false;
				}
				a_state.saveError.clear();
				return true;
			}

			const std::string text = SerializeFlat(values);
			{
				std::ofstream out{ temp, std::ios::binary | std::ios::trunc };
				if (!out) {
					a_state.saveError = PathUtf8(temp) + ": cannot be opened for writing";
					return false;
				}
				out.write(text.data(), static_cast<std::streamsize>(text.size()));
				out.close();
				if (!out) {
					a_state.saveError = PathUtf8(temp) + ": the write failed";
					return false;
				}
			}
			std::filesystem::rename(temp, target, ec);
			if (ec) {
				// a rename can be refused across a MO2 virtual folder; writing the
				// target directly is still better than losing the choice
				ec.clear();
				std::ofstream out{ target, std::ios::binary | std::ios::trunc };
				if (!out) {
					std::filesystem::remove(temp, ec);
					a_state.saveError = PathUtf8(target) + ": cannot be opened for writing";
					return false;
				}
				out.write(text.data(), static_cast<std::streamsize>(text.size()));
				out.close();
				std::filesystem::remove(temp, ec);
				if (!out) {
					a_state.saveError = PathUtf8(target) + ": the write failed";
					return false;
				}
			}

			// read it back and prove the locale is what was asked: the menu must never
			// say "saved" for a write that landed somewhere else (a virtualized copy)
			std::string readBack;
			std::string readError;
			if (!ReadFile(target, readBack)) {
				a_state.saveError = PathUtf8(target) + ": cannot be read back";
				return false;
			}
			std::vector<std::pair<std::string, std::string>> check;
			if (!ParseFlatObject(readBack, check, readError)) {
				a_state.saveError = PathUtf8(target) + ": read-back does not parse: " + readError;
				return false;
			}
			std::string got;
			for (const auto& [key, value] : check) {
				if (key == "locale") {
					got = value;
				}
			}
			if (got != locale) {
				a_state.saveError = PathUtf8(target) + ": read back '" + got + "', expected '" + locale + "'";
				return false;
			}
			a_state.saveError.clear();
			return true;
		}
	}

	void Initialize(const std::filesystem::path& a_dir, std::string_view a_language, std::string_view a_fallback)
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		state.dir = a_dir;
		state.autoLanguage = NormalizeCode(a_language);
		state.autoFallback = NormalizeCode(a_fallback);
		state.saveError.clear();
		ScanLocked(state);
		ReadChoiceLocked(state);
		if (!state.preference.empty()) {
			const auto match = MatchLanguage(state.languages, state.preference);
			if (match.empty()) {
				AppendError(state, "saved language '" + state.preference + "' has no dictionary; using auto");
				state.preference.clear();
			} else {
				state.preference = match;
			}
		}
		ApplyLocked(state, state.preference.empty() ? ResolveAutoLocked(state) : state.preference);
	}

	void Reload()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		ScanLocked(state);
		if (!state.preference.empty()) {
			const auto match = MatchLanguage(state.languages, state.preference);
			if (match.empty()) {
				AppendError(state, "saved language '" + state.preference + "' has no dictionary; using auto");
				state.preference.clear();
			} else {
				state.preference = match;
			}
		}
		ApplyLocked(state, state.preference.empty() ? ResolveAutoLocked(state) : state.preference);
	}

	const std::vector<Language>& Languages()
	{
		return Get().languages;
	}

	std::string Preference()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		return state.preference;
	}

	std::string LanguageCode()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		return state.effective;
	}

	std::string LanguageName()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		for (const auto& lang : state.languages) {
			if (lang.code == state.effective) {
				return lang.name;
			}
		}
		return "English";
	}

	bool SetLanguage(std::string_view a_code)
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		std::string      requested = Trim(a_code);
		if (EqualsNoCase(requested, "auto")) {
			requested.clear();
		}
		std::string target;
		if (requested.empty()) {
			target = ResolveAutoLocked(state);
		} else {
			target = MatchLanguage(state.languages, requested);
			if (target.empty()) {
				state.saveError = "no dictionary for language '" + requested + "'";
				return false;
			}
			requested = target;
		}
		ApplyLocked(state, target);
		state.preference = requested;
		WriteChoiceLocked(state);
		return true;
	}

	std::string SaveError()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		return state.saveError;
	}

	std::string LoadError()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		return state.loadError;
	}

	std::filesystem::path ConfigPath()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		return state.dir / "userConfigs.json";
	}

	const char* Tr(std::string_view a_key)
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		if (a_key.empty()) {
			return "";
		}
		if (state.current) {
			const auto it = state.current->find(std::string{ a_key });
			if (it != state.current->end() && !it->second.empty()) {
				return it->second.c_str();
			}
		}
		return InternLocked(state, a_key);
	}

	namespace Detail
	{
		std::string Format(std::string_view a_key, const char* a_format, std::format_args a_args)
		{
			const std::string_view format = a_format ? std::string_view{ a_format } : std::string_view{};
			bool                   fallback = format.empty();
			if (!fallback && format != a_key && !SamePlaceholders(a_key, format)) {
				auto&            state = Get();
				std::scoped_lock lock{ state.mutex };
				LogOnce(state, "the translation of '" + std::string{ a_key } + "' changes its placeholders; using English");
				fallback = true;
			}
			if (!fallback) {
				try {
					return std::vformat(format, a_args);
				} catch (const std::format_error&) {
					auto&            state = Get();
					std::scoped_lock lock{ state.mutex };
					LogOnce(state, "the translation of '" + std::string{ a_key } + "' does not format; using English");
					fallback = true;
				}
			}
			try {
				return std::vformat(a_key, a_args);
			} catch (...) {
				return std::string{ a_key };
			}
		}
	}

	std::string GameLanguageCode(std::string_view a_sLanguage)
	{
		const std::string name = Lower(Trim(a_sLanguage));
		if (name.empty()) {
			return {};
		}
		if (name == "english") {
			return "en";
		}
		if (name == "french") {
			return "fr";
		}
		if (name == "german") {
			return "de";
		}
		if (name == "italian") {
			return "it";
		}
		if (name == "spanish") {
			return "es";
		}
		if (name == "russian") {
			return "ru";
		}
		if (name == "polish") {
			return "pl";
		}
		if (name == "chinese") {
			return "zh";
		}
		if (name == "taiwanese") {
			return "zh_TW";
		}
		if (name == "korean") {
			return "ko";
		}
		if (name == "japanese") {
			return "ja";
		}
		if (name == "portuguese") {
			return "pt";
		}
		if (name == "brazilianportuguese") {
			return "pt_BR";
		}
		if (name == "czech") {
			return "cs";
		}
		if (name == "hungarian") {
			return "hu";
		}
		if (name == "turkish") {
			return "tr";
		}
		return {};
	}

	std::string ReadFrameworkLanguage(const std::filesystem::path& a_ini)
	{
		std::ifstream in{ a_ini, std::ios::binary };
		if (!in) {
			return {};
		}
		constexpr std::array kCodes{
			std::pair{ std::string_view{ "enablechinese" }, std::string_view{ "zh" } },
			std::pair{ std::string_view{ "enablejapanese" }, std::string_view{ "ja" } },
			std::pair{ std::string_view{ "enablekorean" }, std::string_view{ "ko" } },
			std::pair{ std::string_view{ "enablecyrillic" }, std::string_view{ "ru" } },
			std::pair{ std::string_view{ "enablethai" }, std::string_view{ "th" } },
			std::pair{ std::string_view{ "enableturkish" }, std::string_view{ "tr" } },
			std::pair{ std::string_view{ "enablepolish" }, std::string_view{ "pl" } },
			std::pair{ std::string_view{ "enablevietnamese" }, std::string_view{ "vi" } },
		};
		std::string line;
		bool        fonts = false;
		std::string found;
		int         hits = 0;
		while (std::getline(in, line)) {
			if (!line.empty() && line.back() == '\r') {
				line.pop_back();
			}
			if (line.size() >= 3 && static_cast<unsigned char>(line[0]) == 0xEF && static_cast<unsigned char>(line[1]) == 0xBB &&
				static_cast<unsigned char>(line[2]) == 0xBF) {
				line.erase(0, 3);  // a UTF-8 BOM on the ini's first line
			}
			std::string text = Trim(line);
			if (text.empty() || text.front() == ';' || text.front() == '#') {
				continue;
			}
			if (text.front() == '[') {
				const auto close = text.find(']');
				fonts = close != std::string::npos && EqualsNoCase(Trim(text.substr(1, close - 1)), "Fonts");
				continue;
			}
			if (!fonts) {
				continue;
			}
			const auto equals = text.find('=');
			if (equals == std::string::npos) {
				continue;
			}
			const std::string key = Lower(Trim(text.substr(0, equals)));
			std::string       value = Trim(text.substr(equals + 1));
			const auto        comment = value.find_first_of(";#");
			if (comment != std::string::npos) {
				value = Trim(value.substr(0, comment));
			}
			if (value.size() >= 2 && value.front() == '"' && value.back() == '"') {
				value = value.substr(1, value.size() - 2);
			}
			const bool on = EqualsNoCase(value, "true") || value == "1" || EqualsNoCase(value, "yes") || EqualsNoCase(value, "on");
			if (!on) {
				continue;
			}
			for (const auto& [name, code] : kCodes) {
				if (key == name) {
					++hits;
					found = std::string{ code };
					break;
				}
			}
		}
		return hits == 1 ? found : std::string{};
	}

	void ResetForTests()
	{
		auto&            state = Get();
		std::scoped_lock lock{ state.mutex };
		state.dir.clear();
		state.autoLanguage.clear();
		state.autoFallback.clear();
		state.languages = { Language{ "en", "English" } };
		state.tables.clear();
		state.current.reset();
		state.graveyard.clear();
		state.languageGraveyard.clear();
		state.preference.clear();
		state.effective = "en";
		state.saveError.clear();
		state.loadError.clear();
		state.interned.clear();
		state.logged.clear();
	}

	bool ParseFlatJson(std::string_view a_text, std::vector<std::pair<std::string, std::string>>& a_out, std::string& a_error)
	{
		a_out.clear();
		a_error.clear();
		return ParseFlatObject(a_text, a_out, a_error);
	}
}
