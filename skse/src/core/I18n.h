#pragma once

// Menu localization. The English sentence is the key: a language file under
// lang\<code>.json is a flat {"English sentence": "translation"} object, and a
// key that is missing, empty, or whose file is broken falls back to the English
// sentence itself. Pure C++ (no game, no SKSE) so core-tests runs it against the
// shipped dictionaries.
//
// Nothing here may run at static-init time: the state is a function-local
// static, built on the first call (after DllMain), never a namespace-level
// object - a namespace-level std::atomic<std::shared_ptr<...>> made a sibling
// DLL fail to load with ERROR_DLL_INIT_FAILED before SKSEPlugin_Load ran.

#include <filesystem>
#include <format>
#include <string>
#include <string_view>
#include <tuple>
#include <utility>
#include <vector>

namespace Core::I18n
{
	struct Language
	{
		std::string code;  // "en", "zh_CN", ...
		std::string name;  // shown in the menu, from "$name" in the file or the code
	};

	// Load lang\*.json and the saved choice. Auto tries a_language (the
	// framework's glyph language), then a_fallback (the game's own language),
	// then English: a framework language with no dictionary installed does not
	// hide one for the game's. Either may be empty. Errors never throw and never
	// leave the menu empty: English is always there.
	void Initialize(const std::filesystem::path& a_dir, std::string_view a_language, std::string_view a_fallback = {});

	// Rescan lang\*.json and re-resolve the saved choice. For a translator who
	// drops a file in while the game is running.
	void Reload();

	// English first, then the files by code. template.json is not a language.
	// The reference stays valid until the next Initialize/Reload.
	const std::vector<Language>& Languages();

	// The saved choice: "" = auto (follow the framework), "en" = English, else a code.
	std::string Preference();

	// The language in effect: "en" or a code from Languages().
	std::string LanguageCode();
	std::string LanguageName();

	// Pick a language ("" or "auto" = follow the game) and save the choice.
	// False when the dictionary is missing or does not parse; the previous
	// language then stays in effect. A failed SAVE still changes the language:
	// SaveError() says what could not be written.
	bool SetLanguage(std::string_view a_code);

	// Why the choice could not be saved, "" when it was written and read back.
	// The Language page shows this in amber; it is never swallowed.
	std::string SaveError();
	// Why a dictionary file was skipped, "" when every file loaded.
	std::string LoadError();
	// userConfigs.json, for the message and the translator guide.
	std::filesystem::path ConfigPath();

	namespace Detail
	{
		// implementation of FmtTr; declared first so the template below can call it
		std::string Format(std::string_view a_key, const char* a_format, std::format_args a_args);
	}

	// The translation of a_key, or the English key itself. The returned pointer
	// is valid until the process ends: translations are interned and every table
	// ever used is kept alive, because ImGui may still hold last frame's pointer.
	const char* Tr(std::string_view a_key);

	// Tr + std::format. A translation whose {} placeholders do not match the
	// English one is ignored (the English sentence is used and the key is logged
	// once), so a bad translator edit can never throw into a menu frame.
	template <class... Args>
	std::string FmtTr(std::string_view a_key, Args&&... a_args)
	{
		auto args = std::make_tuple(std::forward<Args>(a_args)...);
		return std::apply(
			[&](auto&... a_values) {
				return Detail::Format(a_key, Tr(a_key), std::make_format_args(a_values...));
			},
			args);
	}

	// "CHINESE" -> "zh", "TAIWANESE" -> "zh_TW", unknown -> "".
	std::string GameLanguageCode(std::string_view a_sLanguage);
	// The glyph language picked in SKSE Menu Framework's SKSEMenuFramework.ini:
	// EnableChinese -> "zh", EnableJapanese -> "ja", ..., "" when the file names
	// no single language (Default, or several at once = Custom).
	std::string ReadFrameworkLanguage(const std::filesystem::path& a_ini);

	// Tests only: forget every loaded table and the saved choice.
	void ResetForTests();

	// Tests only: parse one flat JSON object of strings. False and a message on
	// a syntax error. The menu's dictionaries and userConfigs.json are flat.
	bool ParseFlatJson(std::string_view a_text, std::vector<std::pair<std::string, std::string>>& a_out, std::string& a_error);
}
