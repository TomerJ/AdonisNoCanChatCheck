--!nonstrict
--[[

Copyright 2026 monkey_business

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the “Software”), 
to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, 
and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, 
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, 
DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE 
OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

]]


return function(Vargs)
	local server, service = Vargs.Server, Vargs.Service

	local Settings = server.Settings
	local Functions, Commands, Admin, Anti, Core, HTTP, Logs, Remote, Process, Variables, Deps =
		server.Functions,
		server.Commands,
		server.Admin,
		server.Anti,
		server.Core,
		server.HTTP,
		server.Logs,
		server.Remote,
		server.Process,
		server.Variables,
		server.Deps

	server.Commands.Notification = {
		Prefix = Settings.Prefix,
		Commands = { "notify", "notification", "notice" },
		Args = { "player", "message" },
		Description = "Sends the player a notification",
		Filter = true,
		AdminLevel = "Moderators",
		Function = function(plr: Player, args: { string })
			assert(args[2], "Missing message")

			for _, v in service.GetPlayers(plr, assert(args[1], "Missing player name")) do
				Functions.Notification("Notification", service.Filter(args[2], plr, v), { v })
			end
		end,
	}

	server.Commands.PrivateChat = {
		Prefix = Settings.Prefix,
		Commands = { "privatechat", "dm", "pchat" },
		Args = { "player", "message (optional)" },
		Filter = true,
		Description = "Send a private message to a player",
		AdminLevel = "Moderators",
		Function = function(plr: Player, args: { string })
			assert(args[1], "Missing player name")

			local sessionName = service.HttpService:GenerateGUID(false) --// Used by the private chat windows
			local newSession = Remote.NewSession("PrivateChat")
			local history = {}

			newSession.Data.History = history

			local function getPeerList()
				local peers = {}
				for peer in newSession.Users do
					table.insert(peers, {
						Name = peer.Name,
						DisplayName = peer.DisplayName,
						UserId = peer.UserId,
						--Instance = service.UnWrap(peer);
					})
				end
				return peers
			end

			local function getFilteredHistory(player)
				local canUsersDirectChatAsyncCache = {}
				local newHistory = {}

				for _, historyItem in history do
					local canUsersChat = false
					local newHistoryItem = {
						Message = nil,
						Sender = {
							Name = historyItem.Sender.Name,
							DisplayName = historyItem.Sender.DisplayName,
							UserId = historyItem.Sender.UserId,
							Icon = historyItem.Sender.Icon,
						},
					}

					canUsersChat = true
					newHistoryItem.Sender.IsMessageRestricted = false
					newHistoryItem.Message = canUsersChat and historyItem.Message or nil

					table.insert(newHistory, newHistoryItem)
				end

				return newHistory
			end

			local function systemMessage(msg)
				local data = {
					Name = "* SYSTEM *",
					UserId = 0,
					Icon = 0,
				}
				table.insert(history, {
					Sender = data,
					Message = msg,
				})
				newSession:SendToUsers("PlayerSentMessage", data, msg)
			end

			newSession:ConnectEvent(function(p, cmd, ...)
				local args = table.pack(...)

				if not p then -- System event(s)
					if cmd == "LastUserRemoved" then
						newSession:End()
					end
				else -- Player event(s)
					if cmd == "SendMessage" then
						local message = string.sub(tostring(args[1]), 1, 140)
						local filtered = service.BroadcastFilter(message, p)

						if filtered ~= message then
							Remote.MakeGui(p, "Output", {
								Title = "Filter error",
								Message = "A message filtering error occurred; please try again.",
							})
						else
							local gotIcon, status = service.Players:GetUserThumbnailAsync(
								p.UserId,
								Enum.ThumbnailType.HeadShot,
								Enum.ThumbnailSize.Size48x48
							)
							local data, msg =
								{
									Name = p.Name,
									DisplayName = p.DisplayName,
									UserId = p.UserId,
									Icon = status and gotIcon or "rbxasset://textures/ui/GuiImagePlaceholder.png",
								}, filtered

							table.insert(history, {
								Sender = data,
								Message = msg,
							})

							if #history > 200 then
								table.remove(history, 1)
							end

							for sessionPlayer in newSession.Users do
								local newData = {
									Name = data.Name,
									DisplayName = data.DisplayName,
									UserId = data.UserId,
									Icon = data.Icon,
								}

								local canUsersChat = true
								newData.IsMessageRestricted = false

								local messageToSend = canUsersChat and msg or nil

								newSession:SendToUser(sessionPlayer, "PlayerSentMessage", newData, messageToSend)
							end
						end
					elseif cmd == "LeaveSession" or cmd == "RemovedFromSession" then
						newSession:RemoveUser(p)
						systemMessage(string.format("<i>%s has left the session</i>", p.Name))
						newSession:SendToUsers("UpdatePeerList", getPeerList())

						if p == plr then
							systemMessage("<i>Session ended: Session owner left</i>")
							newSession:End()
						end
					elseif cmd == "EndSession" and p == plr then
						systemMessage("<i>Session ended</i>")
						newSession:End()
					elseif cmd == "AddPlayerToSession" and (p == plr or Admin.CheckAdmin(p)) then
						local peer = args[1]
						local filteredHistory = getFilteredHistory(peer)

						if peer then
							local canUserChatSuccess, canUserChatData =
								pcall(service.TextChatService.CanUserChatAsync, service.TextChatService, peer.UserId)
							if not canUserChatSuccess then
								return Functions.Hint(
									`Unable to add {service.FormatPlayer(peer)} to the session because an error occurred.`,
									{ p }
								)
							end

							if not canUserChatData then
								return Functions.Hint(
									`Unable to add {service.FormatPlayer(peer)} to the session due to them not being able to chat.`,
									{ p }
								)
							end

							newSession:AddUser(peer)
							newSession:SendToUser(peer, "AddedToSession")
							systemMessage(
								string.format(
									"<i>%s added %s to the session</i>",
									service.FormatPlayer(p),
									service.FormatPlayer(peer)
								)
							)
							Remote.MakeGui(peer, "PrivateChat", {
								Owner = plr,
								SessionKey = newSession.SessionKey,
								SessionName = sessionName,
								History = filteredHistory,
								CanManageUsers = Admin.CheckAdmin(peer),
							})
							newSession:SendToUsers("UpdatePeerList", getPeerList())
						end
					elseif cmd == "RemovePlayerFromSession" and (p == plr or Admin.CheckAdmin(p)) then
						local peer = args[1]

						if peer then
							for pr in newSession.Users do
								if peer.UserId and peer.UserId == pr.UserId then
									newSession:SendToUser(pr, "RemovedFromSession")
									newSession:RemoveUser(pr)
									systemMessage(
										string.format("<i>%s removed %s from the session</i>", p.Name, pr.Name)
									)
								end
							end
						end

						newSession:SendToUsers("UpdatePeerList", getPeerList())
					elseif cmd == "GetPeerList" then
						newSession:SendToUser(p, "UpdatePeerList", getPeerList())
					end
				end
			end)

			systemMessage("<i>Chat session started</i>")

			if args[2] then
				local gotIcon, status = service.Players:GetUserThumbnailAsync(
					plr.UserId,
					Enum.ThumbnailType.HeadShot,
					Enum.ThumbnailSize.Size48x48
				)
				local data = {
					Name = plr.Name,
					DisplayName = plr.DisplayName,
					UserId = plr.UserId,
					Icon = status and gotIcon or "rbxasset://textures/ui/GuiImagePlaceholder.png",
				}

				table.insert(history, {
					Sender = data,
					Message = args[2],
				})
			end

			newSession:AddUser(plr)
			Remote.MakeGui(plr, "PrivateChat", {
				Owner = plr,
				SessionKey = newSession.SessionKey,
				SessionName = sessionName,
				History = getFilteredHistory(plr),
				CanManageUsers = true,
			})

			for i, v in service.GetPlayers(plr, args[1]) do
				if v ~= plr then
					local success, canUserChatData =
						pcall(service.TextChatService.CanUserChatAsync, service.TextChatService, v.UserId)
					if not success then
						Functions.Hint(
							`Unable to add {service.FormatPlayer(v)} to the session because an error occurred.`,
							{ plr }
						)
						continue
					end

					if not canUserChatData then
						Functions.Hint(
							`Unable to add {service.FormatPlayer(v)} to the session due to them not being able to chat.`,
							{ plr }
						)
						continue
					end

					newSession:AddUser(v)
					Remote.MakeGui(v, "PrivateChat", {
						Owner = plr,
						SessionKey = newSession.SessionKey,
						SessionName = sessionName,
						History = getFilteredHistory(v),
						CanManageUsers = Admin.CheckAdmin(v),
					})
				end
			end
		end,
	}

	server.Commands.PrivateMessage = {
		Prefix = Settings.Prefix,
		Commands = { "pm", "privatemessage" },
		Args = { "player", "message" },
		Filter = true,
		Description = "Send a private message to a player",
		AdminLevel = "Moderators",
		Function = function(plr: Player, args: { string })
			assert(args[1], "Missing player name")
			assert(args[2], "Missing message")
			for _, v in service.GetPlayers(plr, args[1]) do
				local replyTicket = service.HttpService:GenerateGUID(false)
				Variables.PMtickets[replyTicket] = plr

				Remote.MakeGui(v, "PrivateMessage", {
					Title = `Message from {service.FormatPlayer(plr)}`,
					Player = plr,
					Message = service.Filter(args[2], plr, v),
					replyTicket = replyTicket,
				})
			end
		end,
	}

	server.Commands.TextToSpeech = {
		Prefix = Settings.Prefix,
		Commands = { "tell", "tts", "texttospeech" },
		Args = { "player", "message" },
		Filter = true,
		Description = "[Experimental] Says aloud the supplied text",
		AdminLevel = "Moderators",
		Function = function(plr: Player, args: { string })
			for _, v in service.GetPlayers(plr, args[1]) do
				Remote.Send(v, "Function", "TextToSpeech", args[2])
			end
		end,
	}

	server.Commands.Alert = {
		Alert = {
			Prefix = Settings.Prefix,
			Commands = { "alert", "alarm", "annoy" },
			Args = { "player", "message" },
			Filter = true,
			Description = "Get someone's attention",
			AdminLevel = "Admins",
			Function = function(plr: Player, args: { string })
				for _, v in service.GetPlayers(plr, string.lower(args[1])) do
					Remote.MakeGui(v, "Alert", {
						Message = args[2] and service.Filter(args[2], plr, v) or "Wake up; Your attention is required",
					})
				end
			end,
		},
	}

	server.Commands.MessagePM = {
		MessagePM = {
			Prefix = Settings.Prefix,
			Commands = { "mpm", "messagepm" },
			Args = { "player", "message" },
			Filter = true,
			Description = "Makes a private message on the target player(s) screen.",
			AdminLevel = "Moderators",
			Function = function(plr: Player, args: { string })
				assert(args[1], "Missing player name")
				assert(args[2], "Missing message")

				local Sender = string.format("Message from %s", service.FormatPlayer(plr))
				for _, v in service.GetPlayers(plr, args[1]) do
					Functions.Message(Sender, service.Filter(args[2], plr, v), { v }, true)
				end
			end,
		},
	}

	server.Commands.NotifyPM = {
		Prefix = Settings.Prefix,
		Commands = { "npm", "smallmessagepm", "nmessagepm", "nmsgpm", "npmmsg", "smsgpm", "spmmsg", "smessagepm" },
		Args = { "player", "message" },
		Filter = true,
		Description = "Makes a small private message on the target player(s) screen.",
		AdminLevel = "Moderators",
		Function = function(plr: Player, args: { string })
			assert(args[1], "Missing player name")
			assert(args[2], "Missing message")
			for _, v in service.GetPlayers(plr, args[1]) do
				Remote.RemoveGui(v, "Notify")
				Functions.Notify(`Message from {service.FormatPlayer(plr)}`, service.Filter(args[2], plr, v), { v })
			end
		end,
	}

	server.Commands.ChatNotify = {
		Prefix = Settings.Prefix,
		Commands = { "chatnotify", "chatmsg" },
		Args = { "player", "message" },
		Filter = true,
		Description = "Makes a message in the target player(s)'s chat window",
		AdminLevel = "Moderators",
		Function = function(plr: Player, args: { string }, data: { any })
			for _, v in service.GetPlayers(plr, args[1]) do
				if
					service.TextChatService
					and service.TextChatService.ChatVersion == Enum.ChatVersion.TextChatService
				then
					local TextToUse = args[2]
					if data.Options.Chat ~= true then
						TextToUse = service.SanitizeXML(args[2] or "Hello world!")
					end
					Remote.Send(
						v,
						"Function",
						"DisplaySystemMessageInTextChat",
						nil,
						`<font color="rgb(255, 64, 77)">{service.Filter(TextToUse, plr, v)}</font>`
					)
				else
					Remote.Send(
						v,
						"Function",
						"ChatMessage",
						service.Filter(args[2], plr, v),
						Color3.fromRGB(255, 64, 77)
					)
				end
			end
		end,
	}
end
