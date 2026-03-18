--[[
    
    Empty
        -
]]--

-- SERVICES --
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local openSkill = require("@OpenSkill")

-- MODULES --

-- VARIALBES --
--/Constants
local DEFAULT_WINNER_SCORE = 30
local DEFAULT_LOSER_SCORE = 27

--/References

--/Holders
local fights = serde.decode("json", fs.readFile("build/fights.json"))
local fighterElo = {}
local fighterRecords = {}

--/Events & Functions

-- TYPES --
type FighterRecord = {
	fighterName: string,
	elo: number,

	--/Record
	winCount: number,
	lossCount: number,
	drawCount: number,
	totalFights: number,

	--/Percentage
	winPercentage: number,
	lossPercentage: number,
	drawPercentage: number,
}

type FightInfo = {
	fightID: number,
	fightCardID: number,
	fighter1: string,
	fighter1Outcome: string,
	fighter2: string,
	fighter2Outcome: string,
	bonus: string,
	weightClass: string,
	method: string,
	roundFinished: string,
	timeFinished: string,
	format: string,
	referee: string,
	details: string,
}

-- PRIVATE FUNCTIONS --
function GetFighterElo(figherName: string): openSkill.rating

	--/Create Fighter Elo
	if not fighterElo[figherName] then
		fighterElo[figherName] = openSkill.Rating()
	end

	--/Get Fighter Elo
	return fighterElo[figherName]

end

function UpdateFighterRecords(fightInfo: FightInfo, fighterName: string)

	--/Create Fighter Record if it doesn't exist
	if not fighterRecords[fighterName] then
		fighterRecords[fighterName] = {
			winCount = 0,
			lossCount = 0,
			drawCount = 0,
			totalFights = 0,
			winPercentage = 0,
			lossPercentage = 0,
			drawPercentage = 0,
			elo = 0,
			fighterName = fighterName,
		}
	end

	--/Check if we are fighter1 or fighter2
	local isFighter1 = fighterName == fightInfo.fighter1
	local outcome = isFighter1 and fightInfo.fighter1Outcome or fightInfo.fighter2Outcome

	--/Update the fighter record
	fighterRecords[fighterName].totalFights += 1

	if outcome == "Win" then
		fighterRecords[fighterName].winCount += 1
	elseif outcome == "Loss" then
		fighterRecords[fighterName].lossCount += 1
	elseif outcome == "D" then
		fighterRecords[fighterName].drawCount += 1
	end

	--/Update the win percentage
	fighterRecords[fighterName].winPercentage = fighterRecords[fighterName].winCount / fighterRecords[fighterName].totalFights
	fighterRecords[fighterName].lossPercentage = fighterRecords[fighterName].lossCount / fighterRecords[fighterName].totalFights
	fighterRecords[fighterName].drawPercentage = fighterRecords[fighterName].drawCount / fighterRecords[fighterName].totalFights

end

function SimulateFight(fightInfo: FightInfo)

	--/Check if the fight is a no contest
	if fightInfo.fighter1Outcome == "NC" or fightInfo.fighter2Outcome == "NC" then
		return
	end

	--/Get Winner and Loser
	local winnerName, loserName = GetWinnerAndLoser(fightInfo)

	--/Fetch their elo
	local winnerElo = GetFighterElo(winnerName)
	local loserElo = GetFighterElo(loserName)

	--/Calculate the score
	local score = CalculateScore(fightInfo)

	--/Simulate the fight
	openSkill.Rate({ {winnerElo}, {loserElo} }, { score = score })

	--/Update the fighter records
	UpdateFighterRecords(fightInfo, winnerName)
	UpdateFighterRecords(fightInfo, loserName)
	
end

function CalculateScore(fightInfo: FightInfo): { number }

	local winnerScore = DEFAULT_WINNER_SCORE
	local loserScore = DEFAULT_LOSER_SCORE
	local isScoreDefined = false

	--/Check if method contains "Decision"
	if string.find(fightInfo.method, "Decision") then

		--/Fetch the details
		local tempWinnerScore, tempLoserScore = AverageJudgeScores(fightInfo.details)

		--/Check if the scores are valid
		if tempWinnerScore and tempLoserScore then
			winnerScore = tempWinnerScore
			loserScore = tempLoserScore
			isScoreDefined = true
		end

	else

		--/This is a kind of finish, so we want to give a perfect score
		--/Aka 50-45 if its a 5 round fight or 30-27 if its a 3 round fight

		local tempWinnerScore, tempLoserScore = GetPerfectFinishScore(fightInfo.format)

		if tempWinnerScore and tempLoserScore then
			winnerScore = tempWinnerScore
			loserScore = tempLoserScore
			isScoreDefined = true
		end

	end

	--/Check if its a draw
	if fightInfo.fighter1Outcome == "D" or fightInfo.fighter2Outcome == "D" then
		if isScoreDefined then
			return { winnerScore, loserScore }
		else
			return { winnerScore, winnerScore }
		end
	end

	--/Winner is always the first fighter
	return { winnerScore, loserScore }

end

function GetWinnerAndLoser(fightInfo: FightInfo): (string, string)
	if fightInfo.fighter1Outcome == "Win" then
		return fightInfo.fighter1, fightInfo.fighter2
	elseif fightInfo.fighter2Outcome == "Win" then
		return fightInfo.fighter2, fightInfo.fighter1
	else
		--/!WARNING! DRAW's ARE ALREADY HANDLED
		return fightInfo.fighter1, fightInfo.fighter2
	end
end

function GetPerfectFinishScore(formatStr: string): (number?, number?)
	if formatStr == "No Time Limit" then
		return nil, nil
	end

	-- get the stuff inside parentheses, like "5-5-5" or "15-3-3"
	local roundSection = formatStr:match("%(([^%)]+)%)")
	if not roundSection then
		return nil, nil
	end

	local roundCount = 0

	-- count each number chunk as one round
	for _ in roundSection:gmatch("%d+") do
		roundCount += 1
	end

	if roundCount == 0 then
		return nil, nil
	end

	local winnerScore = roundCount * 10
	local loserScore = roundCount * 9

	return winnerScore, loserScore
end

local function clamp(x: number, minValue: number, maxValue: number): number
	if x < minValue then
		return minValue
	elseif x > maxValue then
		return maxValue
	end
	return x
end

local function RatingToElo(rating, winCount: number, lossCount: number, drawCount: number)
	drawCount = drawCount or 0

	local totalFights = winCount + lossCount + drawCount
	local ord = rating.mu - 3 * rating.sigma

	-- base skill rating from openskill
	local elo = 2500 + math.floor(ord * 55 + 0.5)

	if totalFights > 0 then
		local winRate = winCount / totalFights

		-- small reward for high winrate in general
		local winRateBonus = math.floor((winRate ^ 2) * 250 + 0.5)

		-- extra reward for being undefeated
		local undefeatedBonus = 0
		if lossCount == 0 then
			-- strong early reward, then slows down
			undefeatedBonus = math.floor(math.sqrt(winCount) * 15 + 0.5)
		end

		-- optional slight penalty for lots of losses
		local lossPenalty = math.floor(lossCount * 6 + 0.5)

		elo += winRateBonus + undefeatedBonus - lossPenalty
	end

	return clamp(elo, 1, 5000)
end

function AverageJudgeScores(details: string)
	local totalA = 0
	local totalB = 0
	local count = 0

	for a, b in details:gmatch("(%d+)%s*%-%s*(%d+)") do
		totalA += tonumber(a)
		totalB += tonumber(b)
		count += 1
	end

	if count == 0 then
		return nil
	end

	local avgA = totalA / count
	local avgB = totalB / count

	-- winner first
	if avgA > avgB then
		return Round2(avgA), Round2(avgB)
	else
		return Round2(avgB), Round2(avgA)
	end
end

function Round2(n: number)
	return math.floor(n * 100 + 0.5) / 100
end

function ConvertTableToCSV(headers: { string }, rows: { { [string]: any } }): string

	--/Create the lines
	local lines = {}

	-- header row
	table.insert(lines, table.concat(headers, ","))

	-- data rows
	for _, row in ipairs(rows) do
		local values = {}

		for _, header in ipairs(headers) do
			values[#values + 1] = tostring(row.record[header] or "")
		end

		table.insert(lines, table.concat(values, ","))
	end

	--/Return the lines
	return table.concat(lines, "\n")

end

-- CONNECTIONS --

function Initialize()
    
	print("Initializing BuildFights...")

	fs.removeFile("build/elo.csv")

	for _, fight in ipairs(fights) do
		SimulateFight(fight)
	end

	-- print(fighterElo)

	--

	local eloTable = {}
	for fighterName, elo in pairs(fighterElo) do

		--/Fetch the fighter record
		local record = fighterRecords[fighterName]
		if not record then
			continue
		end

		--/Update the elo
		record.elo = RatingToElo(elo, record.winCount, record.lossCount, record.drawCount)

		--/Round the percentages
		record.winPercentage = Round2(record.winPercentage)
		record.lossPercentage = Round2(record.lossPercentage)
		record.drawPercentage = Round2(record.drawPercentage)

		--/Add the fighter to the elo table
		table.insert(eloTable, { fighterName = fighterName, elo = record.elo, record = record })

	end


	--/Sort the sr table by sr
	table.sort(eloTable, function(a, b) return a.elo > b.elo end)

	local headers = { "fighterName", "elo", "winCount", "lossCount", "drawCount", "totalFights", "winPercentage", "lossPercentage", "drawPercentage" }

	--/Convert the elo table to a csv string
	local csvString = ConvertTableToCSV(headers, eloTable)

	--/Write the csv string to a file
	fs.writeFile("build/elo.csv", csvString)

	--/Print the sr table
	-- for _, fighter in ipairs(eloTable) do
	-- 	print(fighter.fighterName, fighter.elo)
	-- end

	--]]

end
Initialize()