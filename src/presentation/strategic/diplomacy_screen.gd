class_name DiplomacyScreen
extends Control
## Civ-style diplomacy: a full-screen modal with the other faction's leader as a 3D
## bust, their words typed out, and the replies you can make. It only reads the engine
## and emits DiplomacyCommands (command_requested); the owner submits them and calls
## show_result() with the events, and the leader answers in character.
##
## Modes (see open()): "first_contact" (their welcome), "hail" (you opened contact),
## "war_on_you" (they declared war: nothing to answer, it is not your turn) and
## "peace_offer" (accept or refuse) and "border_claim" (they claim a system you share, see BorderRules:
## hand it over, pay, refuse, or close the channel and answer later) and "border_yield" (beaten, they gave
## up a system you claimed).

signal command_requested(cmd: GalaxyCommand)
signal closed

const CHARS_PER_SECOND := 70.0
## The most systems offered at once when you claim one.
const MAX_CLAIMS := 5

var _engine: GalaxyEngine
var _player := ""
var _other := ""
var _mode := ""
var _can_act := true
var _state := ""
var _awaiting := ""  # the command being answered: "peace", "war", "gift", "accept", "refuse"
var _salt := 0

var _portrait: LeaderPortrait
var _name_label: Label
var _title_label: Label
var _empire_label: Label
var _personality_label: Label
var _relation_label: Label
var _opinion_bar: ProgressBar
var _opinion_label: Label
var _opinion_fill: StyleBoxFlat
var _treasury_label: Label
var _speech: RichTextLabel
var _note: Label
var _choices: VBoxContainer
var _reveal := 0.0
var _revealing := false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.03, 0.9)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	margin.add_child(row)

	# Left: the portrait in a frame, with a nameplate.
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.9
	row.add_child(left)
	var frame := UiKit.panel(Color(0.02, 0.03, 0.06, 1.0), Palette.ACTIVE, 2)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(frame)
	_portrait = LeaderPortrait.new()
	_portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait.custom_minimum_size = Vector2(300, 380)
	frame.add_child(_portrait)
	var plate := UiKit.panel()
	left.add_child(plate)
	var plate_box := VBoxContainer.new()
	plate_box.add_theme_constant_override("separation", 1)
	plate.add_child(plate_box)
	_name_label = UiKit.header("", 24, Palette.TEXT)
	plate_box.add_child(_name_label)
	_title_label = UiKit.label("", 14, Palette.TEXT_DIM)
	plate_box.add_child(_title_label)
	_empire_label = UiKit.label("", 14, Palette.ACTIVE)
	plate_box.add_child(_empire_label)
	_personality_label = UiKit.label("", 12, Palette.TEXT_DIM)
	_personality_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_personality_label.custom_minimum_size = Vector2(300, 0)
	plate_box.add_child(_personality_label)

	# Right: relationship, their words, your replies.
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.1
	row.add_child(right)
	right.add_child(UiKit.header("Diplomacy", 20, Palette.ACTIVE))
	var status := UiKit.panel()
	right.add_child(status)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 14)
	status.add_child(status_row)
	_relation_label = UiKit.header("", 18, Palette.GOOD)
	_relation_label.custom_minimum_size = Vector2(110, 0)
	status_row.add_child(_relation_label)
	var opinion_box := VBoxContainer.new()
	opinion_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(opinion_box)
	_opinion_label = UiKit.label("", 13, Palette.TEXT_DIM)
	opinion_box.add_child(_opinion_label)
	_opinion_bar = ProgressBar.new()
	_opinion_bar.min_value = -100
	_opinion_bar.max_value = 100
	_opinion_bar.show_percentage = false
	_opinion_bar.custom_minimum_size = Vector2(160, 12)
	_opinion_fill = StyleBoxFlat.new()
	_opinion_fill.set_corner_radius_all(3)
	_opinion_bar.add_theme_stylebox_override("fill", _opinion_fill)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.1, 0.12, 0.18)
	bar_bg.set_corner_radius_all(3)
	_opinion_bar.add_theme_stylebox_override("background", bar_bg)
	opinion_box.add_child(_opinion_bar)
	_treasury_label = UiKit.label("", 13, Palette.TEXT)
	status_row.add_child(_treasury_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var speech_panel := UiKit.panel(Color(0.05, 0.07, 0.12, 0.96), Palette.PANEL_BORDER, 1)
	speech_panel.custom_minimum_size = Vector2(0, 210)
	speech_panel.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			_skip_reveal())
	right.add_child(speech_panel)
	var speech_box := VBoxContainer.new()
	speech_box.add_theme_constant_override("separation", 8)
	speech_panel.add_child(speech_box)
	_speech = UiKit.rich_text(21)
	_speech.scroll_active = false
	_speech.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speech.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_speech.custom_minimum_size = Vector2(0, 130)
	speech_box.add_child(_speech)
	_note = UiKit.label("", 13, Palette.TEXT_DIM)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speech_box.add_child(_note)

	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 6)
	right.add_child(_choices)


## Starts a conversation with `other_id` from `player_id`'s side.
## can_act: the player may issue commands now (it is their turn).
func open(engine: GalaxyEngine, player_id: String, other_id: String, mode: String, can_act: bool = true) -> void:
	_engine = engine
	_player = player_id
	_other = other_id
	if mode == "hail" and BorderRules.claim(engine.state, other_id, player_id).get("status", "") == "pending":
		mode = "border_claim"  # that first
	_mode = mode
	_can_act = can_act
	_salt = engine.state.turn_number * 7 + hash(other_id) % 13 + hash(mode) % 5
	var data := engine.data
	var faction := _faction()
	var def := LeaderRules.leader(data, faction)
	_portrait.setup(def, Palette.team_color(int(faction.get("team", 0))))
	_name_label.text = def.get("name", faction["name"])
	_title_label.text = def.get("title", "")
	_empire_label.text = faction["name"]
	_personality_label.text = def.get("personality", "")
	_empire_label.add_theme_color_override("font_color", Palette.team_color(int(faction.get("team", 0))))
	visible = true
	_refresh_status()
	match mode:
		"first_contact":
			_say("first_contact", "pleased" if LeaderRules.negotiates(faction) else "angry")
			_state = "first_contact"
		"war_on_you":
			_say("war_on_you", "angry")
			_state = "war_notice"
			var over := BorderRules.live_claim(engine.state, other_id, player_id)
			if not over.is_empty():
				_note.text = "They are coming for %s. Hold it until they tire of the war, or hand it over to end it now." % _system_name(over)
		"peace_offer":
			_say("peace_offer", "neutral")
			_state = "offer"
		"border_claim":
			_say("border_claim", "grim", _claim_note())
			_state = "claim"
		"border_yield":
			_say("claim_ceded", "grim", "The war is over: %s is yours." % _system_name(_our_claim()))
			_state = "after"
		_:
			_say("hail_war" if _at_war() else "greeting", "grim" if _at_war() else "neutral")
			_state = "menu"


func close() -> void:
	_portrait.set_speaking(false)
	visible = false
	_revealing = false
	closed.emit()


func current_text() -> String:
	return _speech.get_parsed_text()


## True while the typewriter is still revealing the leader's words.
func is_revealing() -> bool:
	return _revealing


## The owner calls this after submitting the command this screen emitted.
## `events` are the engine's events; `error` is set when the engine refused it.
func show_result(events: Array[Dictionary], error: String = "") -> void:
	_refresh_status()
	var faction := _faction()
	if not error.is_empty():
		_note.text = error
		_state = "menu"
		_show_choices()
		return
	var kind := _awaiting
	_awaiting = ""
	var key := "farewell"
	var mood := "neutral"
	var note := ""
	match kind:
		"peace":
			key = "peace_refused"
			mood = "grim"
			for e in events:
				if e["type"] == GalaxyEvents.PEACE_SIGNED:
					key = "peace_accepted"
					mood = "pleased"
				elif e["type"] == GalaxyEvents.PEACE_REFUSED:
					note = str(e.get("reason", ""))
		"accept":
			key = "peace_accepted"
			mood = "pleased"
		"refuse":
			key = "offer_declined"
			mood = "angry"
		"war":
			key = "you_declare_war"
			mood = "angry"
		"cede_border":
			key = "border_ceded"
			mood = "pleased"
			note = "%s is theirs now." % _system_name(_claim())
		"pay_border":
			key = "border_paid"
			mood = "neutral"
			note = "You paid %d credits. They drop the claim, for now." % int(_claim().get("tribute", 0))
		"refuse_border":
			key = "border_refused"
			mood = "angry"
			note = "They may attack from turn %d. Until then you can still pay them or hand %s over." % [
					_engine.state.turn_number + BorderRules.GRACE, _system_name(_claim())]
		"claim_border":
			mood = "angry"
			for e in events:
				if e["type"] == GalaxyEvents.BORDER_ANSWERED and e["target"] == _player:
					key = "claim_" + str(e["answer"])
					var name := _system_name(_our_claim())
					match e["answer"]:
						"ceded":
							mood = "grim"
							note = "%s is yours: %d world%s with everything built there." % [name, e["worlds"].size(), "" if e["worlds"].size() == 1 else "s"]
						"paid":
							mood = "grim"
							note = "They pay you %d credits, and you drop the claim." % int(e["credits"])
						_:
							note = "Declare war over it, or the claim lapses on turn %d." % (_engine.state.turn_number + BorderRules.LAPSE)
		"gift":
			key = "gift"
			mood = "pleased"
			note = "You sent %d credits. They like you a little more." % DiplomacyRules.GIFT_CREDITS
		"threat":
			key = "you_declare_war"
			mood = "angry"
		"trade":
			key = "farewell"
			mood = "grim"
			for e in events:
				if e["type"] == GalaxyEvents.TRADE_SIGNED:
					key = "gift"
					mood = "pleased"
					note = "Trade agreement signed: +%d credits a turn for as long as the peace holds." % TradeRules.pact_income(_engine, _player, _other)
				elif e["type"] == GalaxyEvents.TRADE_REFUSED:
					note = str(e.get("reason", ""))
		"aid":
			key = "farewell"
			mood = "grim"
			for e in events:
				if e["type"] == GalaxyEvents.AID_PROMISED:
					key = "peace_accepted"
					mood = "pleased"
					note = "They are sending %d ship(s): watch for their fleet in transit to your home system." % int(e["ships"])
				elif e["type"] == GalaxyEvents.AID_REFUSED:
					note = str(e.get("reason", ""))
		"alliance":
			key = "farewell"
			mood = "grim"
			for e in events:
				if e["type"] == GalaxyEvents.ALLIANCE_SIGNED:
					key = "peace_accepted"
					mood = "pleased"
					note = "Alliance signed. War on one of you is war on both; after %d turns allied you share any victory." % DiplomacyRules.JOINT_VICTORY_TURNS
				elif e["type"] == GalaxyEvents.ALLIANCE_REFUSED:
					note = str(e.get("reason", ""))
		"break_alliance":
			key = "offer_declined"
			mood = "angry"
			note = "The alliance is over."
		"cancel_trade":
			key = "offer_declined"
			mood = "angry"
			note = "The trade agreement is over."
		"market":
			key = "gift"
			mood = "pleased"
			for e in events:
				if e["type"] == GalaxyEvents.MARKET_DEAL:
					note = "%s %d %s for %d credits." % ["Bought" if int(e["amount"]) > 0 else "Sold", absi(int(e["amount"])),
							DepositRules.resource_name(_engine.data, e["resource"]).to_lower(), absi(int(e["credits"]))]
	_say(key, mood, note)
	_state = "menu" if kind not in ["accept", "refuse", "cede_border", "pay_border", "refuse_border"] else "after"
	if not LeaderRules.negotiates(faction):
		_state = "barbarian"


# --- Conversation -------------------------------------------------------------

func _faction() -> Dictionary:
	return _engine.state.faction(_other)


func _at_war() -> bool:
	return _engine.state.at_war(_player, _other)


func _say(key: String, mood: String, note: String = "") -> void:
	var faction := _faction()
	var text := LeaderRules.line(_engine.data, faction, key, _engine.state.faction(_player)["name"], _salt,
			_system_name(_our_claim() if key.begins_with("claim_") else _claim()))
	_salt += 1
	_speech.clear()
	_speech.append_text("[i]“%s”[/i]" % text)
	_note.text = note
	_speech.visible_characters = 0
	_reveal = 0.0
	_revealing = true
	_portrait.set_speaking(true)
	_portrait.set_mood(mood)
	_clear_choices()


func _process(delta: float) -> void:
	if not visible or not _revealing:
		return
	_reveal += delta * CHARS_PER_SECOND
	var total := _speech.get_total_character_count()
	_speech.visible_characters = int(_reveal)
	if int(_reveal) >= total:
		_finish_reveal()


func _skip_reveal() -> void:
	if _revealing:
		_finish_reveal()


func _finish_reveal() -> void:
	_revealing = false
	_speech.visible_characters = -1
	_portrait.set_speaking(false)
	_show_choices()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			if _revealing:
				_skip_reveal()
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if _state in ["menu", "first_contact", "war_notice", "barbarian", "after", "claim"] and not _revealing:
				get_viewport().set_input_as_handled()
				close()


func _clear_choices() -> void:
	for c in _choices.get_children():
		c.queue_free()
		_choices.remove_child(c)


func _choice(text: String, on_pressed: Callable, enabled: bool = true, tip: String = "") -> void:
	var b := UiKit.button(text, on_pressed)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 34)
	b.disabled = not enabled
	b.tooltip_text = tip
	_choices.add_child(b)


func _show_choices() -> void:
	_clear_choices()
	var faction := _faction()
	var s := _engine.state
	var credits := int(s.resources[_player].get("credits", 0))
	var farewell := func() -> void: close()
	match _state:
		"first_contact":
			if LeaderRules.negotiates(faction):
				_choice("Greetings. We come in peace.", func() -> void:
					_state = "menu"
					_say("greeting", "neutral"))
				_choice("We have nothing to discuss.", farewell)
			else:
				_choice("Answer with defiance.", func() -> void:
					_awaiting = "threat"
					show_result([]))
				_choice("Cut the channel.", farewell)
		"war_notice":
			_choice("So be it.", farewell)
			if _can_act:
				_choice("Open negotiations.", func() -> void:
					_state = "menu"
					_say("hail_war", "grim"))
		"offer":
			_choice("Accept their offer of peace.", func() -> void:
				_awaiting = "accept"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "accept_peace")))
			_choice("Refuse.", func() -> void:
				_awaiting = "refuse"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "refuse_peace")))
		"claim":
			_claim_choices()
			_choice("Refuse. %s is ours." % _system_name(_claim()), _answer_claim.bind("refuse_border"), _can_act,
					"They may go to war over it after %d turns." % BorderRules.GRACE)
			_choice("We will answer later.", farewell, true, "No answer by turn %d counts as a refusal." % (int(_claim()["since"]) + BorderRules.ANSWER_TURNS))
		"confirm_cede":
			_choice("Yes. %s is theirs." % _system_name(_claim()), _answer_claim.bind("cede_border"))
			_choice("On second thought, no.", func() -> void:
				_state = "claim" if _claim().get("status", "") == "pending" else "menu"
				_show_choices())
		"barbarian":
			_choice("Answer with defiance.", func() -> void:
				_awaiting = "threat"
				show_result([]))
			_choice("Cut the channel.", farewell)
		"pick_claim":
			_pick_claim_choices()
		"confirm_war":
			_choice("Yes. Declare war on the %s." % faction["name"], func() -> void:
				_awaiting = "war"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "declare_war")))
			_choice("On second thought, no.", func() -> void:
				_state = "menu"
				_show_choices())
		"after":
			_choice("Farewell.", farewell)
		_:
			_menu_choices(faction, credits)


func _menu_choices(faction: Dictionary, credits: int) -> void:
	var war := _at_war()
	var wait_tip := "Wait for your turn."
	var do_peace := func() -> void:
		_awaiting = "peace"
		command_requested.emit(DiplomacyCommand.new(_player, _other, "propose_peace"))
	var do_gift := func() -> void:
		_awaiting = "gift"
		command_requested.emit(DiplomacyCommand.new(_player, _other, "gift"))
	var our_claim := BorderRules.live_claim(_engine.state, _player, _other)
	var ask_war := func() -> void:
		_state = "confirm_war"
		_show_choices()
		_note.text = "War ends any trade and lets fleets attack each other. They will not forget it."
		if not our_claim.is_empty():
			_note.text = "This war is about %s: they make peace once you hold all of it, and give it up if they are badly beaten." % _system_name(our_claim)
	if not BorderRules.live_claim(_engine.state, _other, _player).is_empty():
		_claim_choices()
	if war:
		var proposable: bool = LeaderRules.negotiates(faction) and faction.get("controller", "") != "player"
		_choice("Propose peace.", do_peace, _can_act and proposable, "" if _can_act else wait_tip)
	var gift_tip := "Improves their opinion of you."
	if not _can_act:
		gift_tip = wait_tip
	elif credits < DiplomacyRules.GIFT_CREDITS:
		gift_tip = "Not enough credits."
	_choice("Send a gift (%d credits)." % DiplomacyRules.GIFT_CREDITS, do_gift,
			_can_act and credits >= DiplomacyRules.GIFT_CREDITS, gift_tip)
	var s := _engine.state
	if not war and faction.get("role", "major") == "major" and s.faction(_player).get("role", "major") == "major":
		if TradeRules.has_pact(s, _player, _other):
			_choice("End our trade agreement (+%d credits a turn now)." % TradeRules.pact_income(_engine, _player, _other), func() -> void:
				_awaiting = "cancel_trade"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "cancel_trade")), _can_act, "They will take it badly." if _can_act else wait_tip)
		else:
			var trade_tip := "Both sides earn credits every turn while at peace. They sign if they like you enough (opinion %d+)." % TradeRules.PACT_OPINION
			_choice("Propose a trade agreement.", func() -> void:
				_awaiting = "trade"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "propose_trade")), _can_act and faction.get("controller", "") != "player",
				trade_tip if _can_act else wait_tip)
	if not war and _engine.is_sector() and faction.get("role", "major") == "major" and faction.get("controller", "") != "player":
		var enemy := DiplomacyRules.aid_enemy(_engine, _player)
		if not enemy.is_empty():
			var why := DiplomacyRules.aid_refusal(_engine, _other, _player)
			_choice("Ask for help against the %s." % s.faction(enemy)["name"], func() -> void:
				_awaiting = "aid"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "request_aid")), _can_act,
				("They join your war and send their strongest fleet to your home system for %d turns. It costs you their goodwill." % DiplomacyRules.AID_TURNS
					+ ("" if why.is_empty() else "\nLikely answer: " + why)) if _can_act else wait_tip)
	if not war and faction.get("market", false):
		for k in DepositRules.strategic(_engine.data):
			var price := TradeRules.price(_engine, k)
			if price <= 0:
				continue
			var have := int(s.resources[_player].get(k, 0))
			var lot := 10
			var resource := DepositRules.resource_name(_engine.data, k).to_lower()
			_choice("Sell %d %s (+%d credits)." % [lot, resource, price * lot], func() -> void:
				_awaiting = "market"
				command_requested.emit(MarketCommand.new(_player, k, -lot)), _can_act and have >= lot,
				"You have %d." % have if _can_act else wait_tip)
			var buy := -TradeRules.deal_credits(_engine, k, 5)
			_choice("Buy 5 %s (%d credits)." % [resource, buy], func() -> void:
				_awaiting = "market"
				command_requested.emit(MarketCommand.new(_player, k, 5)), _can_act and credits >= buy,
				"" if _can_act else wait_tip)
	if not war and faction.get("role", "major") == "major" and s.faction(_player).get("role", "major") == "major":
		if DiplomacyRules.allied(s, _player, _other):
			_choice("Break our alliance.", func() -> void:
				_awaiting = "break_alliance"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "break_alliance")), _can_act,
				"They will not forgive it quickly (opinion %d)." % DiplomacyRules.BREAK_ALLIANCE_OPINION if _can_act else wait_tip)
		elif faction.get("controller", "") != "player":
			var why := DiplomacyRules.alliance_refusal(_engine, _other, _player)
			_choice("Propose an alliance.", func() -> void:
				_awaiting = "alliance"
				command_requested.emit(DiplomacyCommand.new(_player, _other, "propose_alliance")), _can_act,
				("Allies defend each other: war on one is war on both. After %d turns allied, if either of you wins, you both do. They need a trade agreement and opinion %d+." \
						% [DiplomacyRules.JOINT_VICTORY_TURNS, DiplomacyRules.ally_opinion(s, _other)]
					+ ("" if why.is_empty() else "\nLikely answer: " + why)) if _can_act else wait_tip)
	if not war and not DiplomacyRules.allied(s, _player, _other):
		if not BorderRules.claimable_systems(_engine, _player, _other).is_empty() and our_claim.is_empty():
			var why := BorderRules.claim_error(_engine, _player, _other)
			_choice("Claim a system from them...", func() -> void:
				_state = "pick_claim"
				_show_choices(), _can_act and why.is_empty(), (why if not why.is_empty() else "Demand one of the systems you share.") if _can_act else wait_tip)
		_choice("Declare war%s." % ("" if our_claim.is_empty() else " over " + _system_name(our_claim)), ask_war, _can_act, "" if _can_act else wait_tip)
	_choice("Farewell.", func() -> void: close())


# --- Border claims (BorderRules) ----------------------------------------------

## Their latest claim on a system of ours.
func _claim() -> Dictionary:
	return BorderRules.claim(_engine.state, _other, _player)


func _system_name(claim: Dictionary) -> String:
	return "" if claim.is_empty() else BorderRules.system_name(_engine, claim["system"])


func _answer_claim(action: String) -> void:
	_awaiting = action
	command_requested.emit(DiplomacyCommand.new(_player, _other, action))


## Our latest claim on a system of theirs.
func _our_claim() -> Dictionary:
	return BorderRules.claim(_engine.state, _player, _other)


## Which system to claim from them (the likeliest prizes first), as far as you know what they hold.
func _pick_claim_choices() -> void:
	var vis := _engine.visible_cells(_player)
	var shown := 0
	for id in BorderRules.claimable_systems(_engine, _player, _other):
		var theirs := 0
		var ours := 0
		for p: Planet in _engine.state.planets.values():
			if p.system_id == id:
				var owner := _engine.known_owner(_player, p, vis)
				theirs += int(owner == _other)
				ours += int(owner == _player)
		if theirs == 0 or shown >= MAX_CLAIMS:
			continue
		shown += 1
		_choice("Claim %s (they hold %d world%s, you hold %d)." % [BorderRules.system_name(_engine, id), theirs, "" if theirs == 1 else "s", ours],
				func() -> void:
					_awaiting = "claim_border"
					command_requested.emit(DiplomacyCommand.new(_player, _other, "claim_border", id)))
	_note.text = "Their fleets are %s. The weaker they feel, the likelier they are to hand it over, or to pay you to drop it. Either way they will like you less." % _fleet_odds() \
			if shown > 0 else "You don't know of any system of theirs worth claiming."
	_choice("Never mind.", func() -> void:
		_state = "menu"
		_note.text = ""
		_show_choices())


## How their fleets compare with yours, in words.
func _fleet_odds() -> String:
	var ratio := DiplomacyRules.military_strength(_engine, _other) / maxf(1.0, DiplomacyRules.military_strength(_engine, _player))
	return "much stronger than yours" if ratio >= 1.6 else ("stronger than yours" if ratio >= 1.15 \
			else ("a match for yours" if ratio >= 0.85 else ("weaker than yours" if ratio >= 0.6 else "much weaker than yours")))


## What is at stake: your worlds there and how their fleets compare with yours.
func _claim_note() -> String:
	var worlds := BorderRules.worlds_in(_engine, _player, _claim()["system"])
	var pop := 0
	for p in worlds:
		for b in p.colonies():
			pop += EmpireRules.pop(b)
	return "You hold %d world%s in %s%s. Their fleets are %s." % [worlds.size(), "" if worlds.size() == 1 else "s",
			_system_name(_claim()), " with %d pop" % pop if pop > 0 else "", _fleet_odds()]


## The two ways to settle a claim: hand the system over, or (before it comes to war) pay.
func _claim_choices() -> void:
	var c := _claim()
	var name := _system_name(c)
	var worlds := BorderRules.worlds_in(_engine, _player, c["system"])
	var names := PackedStringArray()
	for p in worlds:
		names.append(p.name)
	_choice("Hand over %s (%d world%s)%s." % [name, worlds.size(), "" if worlds.size() == 1 else "s", " to end the war" if _at_war() else ""], func() -> void:
		_state = "confirm_cede"
		_show_choices()
		_note.text = "You lose %s, with everything built there. Your ships and heroes come home." % ", ".join(names),
		_can_act, ", ".join(names))
	if BorderRules.answer_error(_engine, c, "pay_border") == "There is no claim to answer":
		return
	var poor := BorderRules.answer_error(_engine, c, "pay_border")
	_choice("Pay them off (%d credits)." % int(c["tribute"]), _answer_claim.bind("pay_border"), _can_act and poor.is_empty(),
			poor if not poor.is_empty() else "They drop the claim for at least %d turns." % int(BorderRules.COOLDOWN["paid"]))


func _refresh_status() -> void:
	var s := _engine.state
	var war := _at_war()
	var allied := DiplomacyRules.allied(s, _player, _other)
	_relation_label.text = "AT WAR" if war else ("ALLIED" if allied else "AT PEACE")
	_relation_label.add_theme_color_override("font_color", Palette.BAD if war else Palette.GOOD)
	var opinion := s.opinion(_other, _player)
	_opinion_bar.value = opinion
	_opinion_fill.bg_color = Palette.BAD.lerp(Palette.GOOD, (opinion + 100) / 200.0)
	_opinion_label.text = "Their opinion of you: %+d (%s)" % [opinion, opinion_word(opinion)]
	var t := DiplomacyRules.temperament(s, _other)
	if allied:
		var age := DiplomacyRules.alliance_age(s, _player, _other)
		_opinion_label.text += " · allied %d turn%s%s" % [age, "" if age == 1 else "s",
				" (shared victory)" if age >= DiplomacyRules.JOINT_VICTORY_TURNS else ", shared victory at %d" % DiplomacyRules.JOINT_VICTORY_TURNS]
	if DiplomacyRules.TEMPERAMENTS.has(t):
		_opinion_label.text += " · " + DiplomacyRules.TEMPERAMENTS[t]["name"]
		_opinion_label.tooltip_text = DiplomacyRules.TEMPERAMENTS[t]["text"]
		_opinion_label.mouse_filter = Control.MOUSE_FILTER_PASS
	var rub := 0 if war else BorderRules.friction(_engine, _other, _player)
	if rub > 0:
		_opinion_label.text += " · crowded, %d a turn" % -rub
		_opinion_label.tooltip_text += "\nThey are running out of worlds to settle, and you share %d star systems with them. That sours them by %d a turn. Gifts and trade help." % [
				BorderRules.shared_systems(_engine, _other, _player).size(), rub]
	_treasury_label.text = "Treasury: %d" % int(s.resources[_player].get("credits", 0))


static func opinion_word(opinion: int) -> String:
	if opinion <= -60:
		return "hostile"
	if opinion <= -25:
		return "unfriendly"
	if opinion < 10:
		return "wary"
	if opinion < 40:
		return "cordial"
	if opinion < 70:
		return "friendly"
	return "devoted"
