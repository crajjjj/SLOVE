#pragma once

// The SLO VE pages in SKSE Menu Framework's Mod Control Panel: one page per
// section of SLOVE.toml (drawn from Core::Model), plus the menu's own Language page.

namespace Menu
{
	// Load the language choice and the dictionaries. Called once at kDataLoaded,
	// before Register: the sidebar titles are registered in the startup language.
	// Safe when there is no lang folder: English stays.
	void InitializeLocalization();

	// Called once, at kDataLoaded. Does nothing (and logs why) when the framework
	// is missing or too old; the plugin then stays loaded and inert.
	void Register();
}
