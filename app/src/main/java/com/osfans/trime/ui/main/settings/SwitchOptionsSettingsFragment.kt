/*
 * SPDX-FileCopyrightText: 2026 MyTrime contributors
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

package com.osfans.trime.ui.main.settings

import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.PopupMenu
import android.widget.Toast
import androidx.fragment.app.Fragment
import androidx.lifecycle.lifecycleScope
import com.osfans.trime.R
import com.osfans.trime.core.RimeApi
import com.osfans.trime.core.RimeConfig
import com.osfans.trime.daemon.RimeDaemon
import com.osfans.trime.daemon.RimeSession
import com.osfans.trime.data.theme.Theme
import com.osfans.trime.data.theme.ThemeManager
import com.osfans.trime.ime.dialog.EnabledSchemaPickerDialog
import com.osfans.trime.ime.switches.SwitchOptionAdapter
import com.osfans.trime.ime.switches.SwitchOptionEntry
import com.osfans.trime.util.AppUtils
import kotlinx.coroutines.launch
import splitties.views.dsl.recyclerview.recyclerView
import splitties.views.recyclerview.gridLayoutManager

class SwitchOptionsSettingsFragment : Fragment() {
    private lateinit var rime: RimeSession
    private var popupMenu: PopupMenu? = null

    private val saveOptions by lazy {
        RimeConfig.openConfig("default").use {
            it.getList("switcher/save_options", RimeConfig::getString).toSet()
        }
    }

    private val staticEntries by lazy {
        arrayOf(
            SwitchOptionEntry.Static(
                getString(R.string.theme),
                R.drawable.ic_baseline_color_lens_24,
                SwitchOptionEntry.Static.Type.ThemeList,
            ),
            SwitchOptionEntry.Static(
                getString(R.string.schemata),
                R.drawable.ic_round_view_list_24,
                SwitchOptionEntry.Static.Type.SchemaList,
            ),
            SwitchOptionEntry.Static(
                getString(R.string.update_config),
                R.drawable.ic_baseline_sync_24,
                SwitchOptionEntry.Static.Type.UpdateConfig,
            ),
            SwitchOptionEntry.Static(
                getString(R.string.virtual_keyboard),
                R.drawable.ic_baseline_keyboard_24,
                SwitchOptionEntry.Static.Type.Keyboard,
            ),
        )
    }

    private val adapter by lazy {
        object : SwitchOptionAdapter() {
            override val theme: Theme = ThemeManager.activeTheme

            override fun onItemClick(
                view: View,
                entry: SwitchOptionEntry,
            ) {
                handleEntryClick(view, entry)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        rime = RimeDaemon.createSession(SESSION_NAME)
    }

    override fun onDestroy() {
        popupMenu?.dismiss()
        popupMenu = null
        RimeDaemon.destroySession(SESSION_NAME)
        super.onDestroy()
    }

    override fun onCreateView(
        inflater: LayoutInflater,
        container: ViewGroup?,
        savedInstanceState: Bundle?,
    ): View = requireContext().recyclerView {
        layoutManager = gridLayoutManager(4)
        adapter = this@SwitchOptionsSettingsFragment.adapter
    }

    override fun onViewCreated(
        view: View,
        savedInstanceState: Bundle?,
    ) {
        refreshEntries()
    }

    private fun refreshEntries() {
        viewLifecycleOwner.lifecycleScope.launch {
            val switches = rime.runOnReady { currentSchema().switches }
            adapter.submitList(
                listOf(
                    *staticEntries,
                    *switches.mapNotNull { SwitchOptionEntry.fromSwitch(rime, it) }.toTypedArray(),
                ),
            )
        }
    }

    private suspend fun RimeApi.applyOption(option: String, value: Boolean) {
        setRuntimeOption(option, value)
        if (option in saveOptions) {
            RimeConfig.openUserConfig("user").use {
                it.setBool("var/option/$option", value)
            }
        }
    }

    private fun handleEntryClick(
        view: View,
        entry: SwitchOptionEntry,
    ) {
        when (entry) {
            is SwitchOptionEntry.Static -> handleStaticEntry(entry)
            is SwitchOptionEntry.Custom -> handleCustomEntry(view, entry)
        }
    }

    private fun handleStaticEntry(entry: SwitchOptionEntry.Static) {
        when (entry.type) {
            SwitchOptionEntry.Static.Type.SchemaList -> {
                viewLifecycleOwner.lifecycleScope.launch {
                    val dialog =
                        rime.runOnReady {
                            EnabledSchemaPickerDialog.build(this, viewLifecycleOwner.lifecycleScope, requireContext()) {
                                setNegativeButton(R.string.enable_schemata) { _, _ ->
                                    AppUtils.launchMainToSchemaList(requireContext())
                                }
                            }
                        }
                    dialog.show()
                }
            }
            SwitchOptionEntry.Static.Type.UpdateConfig -> {
                viewLifecycleOwner.lifecycleScope.launch {
                    rime.runOnReady { updateConfig() }
                    Toast.makeText(requireContext(), R.string.done, Toast.LENGTH_SHORT).show()
                    refreshEntries()
                }
            }
            SwitchOptionEntry.Static.Type.Keyboard -> AppUtils.launchMainToKeyboard(requireContext())
            SwitchOptionEntry.Static.Type.ThemeList -> {
                viewLifecycleOwner.lifecycleScope.launch {
                    val dialog =
                        ThemePickerDialog.build(viewLifecycleOwner.lifecycleScope, requireContext()) {
                            rime.runOnReady { commitComposition() }
                        }
                    dialog.show()
                }
            }
        }
    }

    private fun handleCustomEntry(
        view: View,
        entry: SwitchOptionEntry.Custom,
    ) {
        val options = entry.switch.options
        if (options.isEmpty()) {
            viewLifecycleOwner.lifecycleScope.launch {
                rime.runOnReady {
                    val oldValue = getRuntimeOption(entry.switch.name)
                    applyOption(entry.switch.name, !oldValue)
                }
                refreshEntries()
            }
            return
        }

        val popup = PopupMenu(requireContext(), view)
        val menu = popup.menu
        entry.switch.states.forEachIndexed { i, state ->
            menu.add(0, 0, 0, state).setOnMenuItemClickListener {
                viewLifecycleOwner.lifecycleScope.launch {
                    rime.runOnReady {
                        options.forEachIndexed { j, option ->
                            applyOption(option, i == j)
                        }
                    }
                    refreshEntries()
                }
                true
            }
        }
        popupMenu?.dismiss()
        popupMenu = popup
        popup.show()
    }

    private companion object {
        const val SESSION_NAME = "settings-switch-options"
    }
}
