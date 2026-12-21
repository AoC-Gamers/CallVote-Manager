#if defined _cvb_model_included
	#endinput
#endif
#define _cvb_model_included

enum struct PlayerRestrictionInfo
{
	int AccountId;
	int RestrictionMask;
	int CreatedTimestamp;
	int DurationMinutes;
	int ExpiresTimestamp;
	int AdminAccountId;
	SourceDB DbSource;
	ReplySource CommandReplySource;
	char Reason[128];

	void Reset(int accountId = 0)
	{
		this.AccountId = accountId;
		this.RestrictionMask = 0;
		this.CreatedTimestamp = 0;
		this.DurationMinutes = 0;
		this.ExpiresTimestamp = 0;
		this.AdminAccountId = 0;
		this.DbSource = SourceDB_Unknown;
		this.CommandReplySource = SM_REPLY_TO_CONSOLE;
		this.Reason[0] = '\0';
	}

	void GetReason(char[] buffer, int maxlen)
	{
		strcopy(buffer, maxlen, this.Reason);
	}

	void SetReason(const char[] reason)
	{
		strcopy(this.Reason, sizeof(this.Reason), reason);
	}

	bool IsBanned()
	{
		return this.RestrictionMask > 0 && !this.IsExpired();
	}

	bool IsExpired()
	{
		if (this.IsPermanent())
			return false;

		return GetTime() >= this.ExpiresTimestamp;
	}

	bool IsPermanent()
	{
		return this.ExpiresTimestamp == 0 && this.RestrictionMask > 0;
	}
}

int CVB_GetExpirationTimestamp(int durationMinutes)
{
	return (durationMinutes <= 0) ? 0 : (GetTime() + (durationMinutes * 60));
}
