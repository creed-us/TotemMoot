local lu = require("luaunit")
local client = require("client")

TestEvents = {}

function TestEvents:setUp()
	self.client = client.New()
	self.events = self.client:Load("TotemMoot", { "Core/Events.lua" }).Events
	self.frame = self.client.frames[1]
end

function TestEvents:testHandlersGetTheEventAndItsArguments()
	local got
	self.events.On("TEST", function(...)
		got = { ... }
	end)
	self.client:Fire("TEST", 1, 2)
	lu.assertEquals(got, { "TEST", 1, 2 })
end

function TestEvents:testRegisteredOnlyWhileSomethingListens()
	local function First() end
	local function Second() end
	self.events.On("TEST", First)
	self.events.On("TEST", Second)
	self.events.Off("TEST", First)
	lu.assertTrue(self.frame.events.TEST)
	self.events.Off("TEST", Second)
	lu.assertNil(self.frame.events.TEST)
end

function TestEvents:testAddingTwiceCallsOnce()
	local calls = 0
	local function Handler()
		calls = calls + 1
	end
	self.events.On("TEST", Handler)
	self.events.On("TEST", Handler)
	self.client:Fire("TEST")
	lu.assertEquals(calls, 1)
end

function TestEvents:testUnsubscribingDuringDispatchSkipsNobody()
	local calls = 0
	local function Once()
		calls = calls + 1
		self.events.Off("TEST", Once)
	end
	self.events.On("TEST", Once)
	self.events.On("TEST", function()
		calls = calls + 10
	end)
	self.client:Fire("TEST")
	self.client:Fire("TEST")
	lu.assertEquals(calls, 21)
end
