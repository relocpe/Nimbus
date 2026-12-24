using System;
using System.Collections.Generic;
using System.Linq;
using Nimbus.Core;

namespace Nimbus;

/// <summary>State added with the 1.9.3 review: notice actions, Telegram, encrypted DNS, «Не открывается сайт».</summary>
internal sealed partial class HudModel
{
    // ---- notice actions ----
    private bool noticeDiagnostics, noticeCopy, noticeMethods;
    private string noticeActionTitle = "";
    public bool NoticeDiagnostics { get => noticeDiagnostics; set => Set(ref noticeDiagnostics, value); }
    public bool NoticeCopy { get => noticeCopy; set => Set(ref noticeCopy, value); }
    public bool NoticeMethods { get => noticeMethods; set => Set(ref noticeMethods, value); }
    public string NoticeActionTitle { get => noticeActionTitle; set { if (Set(ref noticeActionTitle, value)) Raise(nameof(HasNoticeAction)); } }
    public bool HasNoticeAction => noticeActionTitle.Length > 0;
    public Action? NoticeAction;
    public Action OpenMethods = () => { };
    public Action CopyReport = () => { };

    /// <summary>Strategy choice and the game switch do nothing during a test, so they look it too.</summary>
    public bool CanChange => !Busy && !Testing;

    // ---- Способы ----
    private IReadOnlyList<StrategyRow> strategyRows = Array.Empty<StrategyRow>();
    public IReadOnlyList<StrategyRow> StrategyRows { get => strategyRows; set => Set(ref strategyRows, value); }
    public Action<TestRow> ShowTestError = _ => { };

    // ---- Списки ----
    private bool listsBuiltIn;
    private IReadOnlyList<ListRow> ownLists = Array.Empty<ListRow>(), builtInLists = Array.Empty<ListRow>();
    public bool ListsBuiltIn { get => listsBuiltIn; set { if (Set(ref listsBuiltIn, value)) Raise(nameof(ListsOwn), nameof(ListsOwnEmpty)); } }
    public bool ListsOwn => !listsBuiltIn;
    public IReadOnlyList<ListRow> OwnLists { get => ownLists; set => Set(ref ownLists, value); }
    public IReadOnlyList<ListRow> BuiltInLists { get => builtInLists; set => Set(ref builtInLists, value); }
    public string OwnTabTitle => "Свои адреса · " + UserEntries.Count;
    public bool ListsOwnEmpty => ListsOwn && UserEntries.Count == 0;

    // ---- Telegram ----
    private bool telegramOn, telegramRunning;
    private int telegramPort = TelegramProxy.DefaultPort;
    private string telegramSecret = "", telegramPortText = TelegramProxy.DefaultPort.ToString(System.Globalization.CultureInfo.InvariantCulture);
    private ServiceHealth telegram = ServiceHealth.Off;
    public bool TelegramOn { get => telegramOn; set { if (Set(ref telegramOn, value)) Raise(nameof(TelegramText), nameof(TelegramOk), nameof(TelegramBad)); } }
    public bool TelegramRunning { get => telegramRunning; set => Set(ref telegramRunning, value); }
    public int TelegramPort { get => telegramPort; set { if (Set(ref telegramPort, value)) Raise(nameof(TelegramLink)); } }
    public string TelegramPortText { get => telegramPortText; set => Set(ref telegramPortText, value); }
    public string TelegramSecret { get => telegramSecret; set { if (Set(ref telegramSecret, value)) Raise(nameof(TelegramLink)); } }
    public string TelegramLink => TelegramProxy.Link(EncryptedDns.Loopback, telegramPort, telegramSecret);
    public ServiceHealth Telegram { get => telegram; set { if (Set(ref telegram, value)) Raise(nameof(TelegramText), nameof(TelegramOk), nameof(TelegramBad)); } }
    private int? telegramMs;
    public int? TelegramMs { get => telegramMs; set { if (Set(ref telegramMs, value)) Raise(nameof(TelegramText)); } }
    /// <summary>Like the Discord and YouTube tiles: the connect time in ms.</summary>
    public string TelegramText => !telegramOn ? "—" : telegram switch
    {
        ServiceHealth.Ok => telegramMs is { } v ? v.ToString(System.Globalization.CultureInfo.InvariantCulture) + " мс" : "—",
        ServiceHealth.Bad => "нет ответа",
        _ => "—",
    };
    public bool TelegramOk => telegramOn && telegram == ServiceHealth.Ok;
    public bool TelegramBad => telegramOn && telegram == ServiceHealth.Bad;
    public Action ToggleTelegram = () => { };
    public Action ConnectTelegram = () => { };
    public Action CopyTelegramLink = () => { };
    public Action CommitTelegramPort = () => { };

    // ---- encrypted DNS ----
    private bool encryptedDnsOn, youtubeDnsPicked;
    public bool EncryptedDnsOn { get => encryptedDnsOn; set { if (Set(ref encryptedDnsOn, value)) Raise(nameof(OfferEncryptedDns)); } }
    public bool YoutubeDnsPicked { get => youtubeDnsPicked; set { if (Set(ref youtubeDnsPicked, value)) Raise(nameof(YoutubeDnsText)); } }
    public string YoutubeDnsText => youtubeDnsPicked ? "адрес выбран" : "стандартный";
    public Action ToggleEncryptedDns = () => { };
    /// <summary>The DNS check found substituted answers and ours is off: one button turns it on.</summary>
    public bool OfferEncryptedDns => !encryptedDnsOn && DnsSubstituted;

    // ---- «Не открывается сайт» ----
    private string siteInput = "", siteVerdict = "", siteTarget = "";
    private bool siteChecking, siteCanAdd, siteRechecked;
    private IReadOnlyList<SiteStepRow> siteRows = Array.Empty<SiteStepRow>();
    public string SiteInput { get => siteInput; set { if (Set(ref siteInput, value)) Raise(nameof(CanCheckSite)); } }
    public string SiteVerdict { get => siteVerdict; set { if (Set(ref siteVerdict, value)) Raise(nameof(HasSiteVerdict)); } }
    public bool HasSiteVerdict => siteVerdict.Length > 0;
    public string SiteTarget { get => siteTarget; set => Set(ref siteTarget, value); }
    public bool SiteChecking { get => siteChecking; set { if (Set(ref siteChecking, value)) Raise(nameof(CanCheckSite), nameof(SiteCheckTitle)); } }
    public bool SiteCanAdd { get => siteCanAdd; set => Set(ref siteCanAdd, value); }
    public bool SiteRechecked { get => siteRechecked; set => Set(ref siteRechecked, value); }
    public IReadOnlyList<SiteStepRow> SiteRows { get => siteRows; set { if (Set(ref siteRows, value)) Raise(nameof(HasSiteRows)); } }
    public bool HasSiteRows => siteRows.Count > 0;
    public bool CanCheckSite => !siteChecking && SiteCheck.Target(siteInput) != null;
    public string SiteCheckTitle => siteChecking ? "Проверяем…" : "Проверить";
    public Action CheckSite = () => { };
    public Action AddSiteToList = () => { };

    public void RaiseReview() => Raise(nameof(CanChange), nameof(OwnTabTitle), nameof(ListsOwnEmpty), nameof(OfferEncryptedDns));
}
