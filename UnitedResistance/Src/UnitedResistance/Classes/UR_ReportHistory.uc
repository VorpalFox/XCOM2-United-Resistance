//---------------------------------------------------------------------------------------
//  FILE:    UR_ReportHistory.uc
//  PURPOSE: Bug reports (issue #63): the game's history as bytes, to send with a report, and opened again from them.
//           The mod cannot read a save file, but a save is mostly the history, which the game serializes itself for
//           the network: SendHistory puts its pieces (eGDT_History) in the network manager's queue (OutGameData),
//           readable from script. Capture takes them out; Serialize packs them ("URH1", then each piece); Inject
//           puts them back as received pieces (InGameData), which the game reassembles like a history from a host:
//           a developer's game then opens the reported game the way a client joins one.
//---------------------------------------------------------------------------------------

class UR_ReportHistory extends Object;

/// The current history's pieces, as the game would send them to a client (none left in the network queue).
static function Capture(out array<XComGameStateNetworkManager.PendingGameData> Pieces)
{
	local XComGameStateNetworkManager NetMgr;
	local array<byte> BaseData;
	local int Idx, Before;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	Before = NetMgr.OutGameData.Length;
	// SendHistory also becomes the base of the next partial histories (BaseHistoryData): sent to nobody, the host's
	// next partial history to its players would be a delta from a base they never got. Kept as it was.
	BaseData = NetMgr.BaseHistoryData;
	NetMgr.SendHistory(`XCOMHISTORY, `XEVENTMGR);
	NetMgr.BaseHistoryData = BaseData;
	Idx = Before;
	while (Idx < NetMgr.OutGameData.Length)
	{
		if (NetMgr.OutGameData[Idx].GameDataType == eGDT_History)
		{
			Pieces.AddItem(NetMgr.OutGameData[Idx]);
			NetMgr.OutGameData.Remove(Idx, 1);
		}
		else
			++Idx;
	}
	class'UR_Log'.static.Add("ReportHistory: " $ Pieces.Length $ " history pieces captured (queue " $ Before $ " -> " $ NetMgr.OutGameData.Length
		$ "), " $ `XCOMHISTORY.GetNumGameStates() $ " frames");
}

/// "URH1", the piece count, then per piece: total, offset, history index, order index, length, bytes.
static function Serialize(const out array<XComGameStateNetworkManager.PendingGameData> Pieces, out array<byte> Bytes)
{
	local int Idx, B;

	AddByte(Bytes, 85); AddByte(Bytes, 82); AddByte(Bytes, 72); AddByte(Bytes, 49);
	AddInt32(Bytes, Pieces.Length);
	for (Idx = 0; Idx < Pieces.Length; ++Idx)
	{
		AddInt32(Bytes, Pieces[Idx].TotalBunches);
		AddInt32(Bytes, Pieces[Idx].BunchOffset);
		AddInt32(Bytes, Pieces[Idx].HistoryIndex);
		AddInt32(Bytes, Pieces[Idx].OrderIndex);
		AddInt32(Bytes, Pieces[Idx].GameStateRaw.Length);
		for (B = 0; B < Pieces[Idx].GameStateRaw.Length; ++B)
			Bytes.AddItem(Pieces[Idx].GameStateRaw[B]);
	}
}

/// The pieces of Serialize's bytes (false if they are not ours).
static function bool Deserialize(const out array<byte> Bytes, out array<XComGameStateNetworkManager.PendingGameData> Pieces)
{
	local XComGameStateNetworkManager.PendingGameData Piece;
	local int Pos, Count, Idx, Length;

	if (Bytes.Length < 8 || Bytes[0] != 85 || Bytes[1] != 82 || Bytes[2] != 72 || Bytes[3] != 49)
		return false;
	Pos = 4;
	Count = GetInt32(Bytes, Pos);
	for (Idx = 0; Idx < Count; ++Idx)
	{
		Piece.GameDataType = eGDT_History;
		Piece.PendingState = ePDS_NotHandled;
		Piece.ConnectionIndex = 0;
		Piece.TotalBunches = GetInt32(Bytes, Pos);
		Piece.BunchOffset = GetInt32(Bytes, Pos);
		Piece.HistoryIndex = GetInt32(Bytes, Pos);
		Piece.OrderIndex = GetInt32(Bytes, Pos);
		Length = GetInt32(Bytes, Pos);
		if (Length < 0 || Pos + Length > Bytes.Length)
			return false;
		Piece.GameStateRaw.Length = 0;
		while (Piece.GameStateRaw.Length < Length)
			Piece.GameStateRaw.AddItem(Bytes[Pos + Piece.GameStateRaw.Length]);
		Pos += Length;
		Pieces.AddItem(Piece);
	}
	return true;
}

/// The pieces as received from a host on connection 0: the game reassembles them and calls its history delegates.
static function Inject(const out array<XComGameStateNetworkManager.PendingGameData> Pieces)
{
	local XComGameStateNetworkManager NetMgr;
	local XComGameStateNetworkManager.PendingGameData Piece;
	local int Idx;

	NetMgr = class'UR_NetSpike'.static.GetNetMgr();
	for (Idx = 0; Idx < Pieces.Length; ++Idx)
	{
		Piece = Pieces[Idx];
		Piece.PendingState = ePDS_NotHandled;
		Piece.ConnectionIndex = 0;
		NetMgr.InGameData.AddItem(Piece);
	}
	class'UR_Log'.static.Add("ReportHistory: " $ Pieces.Length $ " history pieces given to the network manager as received");
}

/// The pieces' bytes end to end (for ReceiveHistory, if the game wants the whole history at once).
static function Concatenate(const out array<XComGameStateNetworkManager.PendingGameData> Pieces, out array<byte> Raw)
{
	local int Idx, B;

	for (Idx = 0; Idx < Pieces.Length; ++Idx)
		for (B = 0; B < Pieces[Idx].GameStateRaw.Length; ++B)
			Raw.AddItem(Pieces[Idx].GameStateRaw[B]);
}

static function AddByte(out array<byte> Bytes, int Value)
{
	Bytes.AddItem(Value & 255);
}

static function AddInt32(out array<byte> Bytes, int Value)
{
	AddByte(Bytes, Value);
	AddByte(Bytes, Value >>> 8);
	AddByte(Bytes, Value >>> 16);
	AddByte(Bytes, Value >>> 24);
}

static function int GetInt32(const out array<byte> Bytes, out int Pos)
{
	local int Value;

	Value = Bytes[Pos] | (Bytes[Pos + 1] << 8) | (Bytes[Pos + 2] << 16) | (Bytes[Pos + 3] << 24);
	Pos += 4;
	return Value;
}
