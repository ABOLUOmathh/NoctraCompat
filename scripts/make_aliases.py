#!/usr/bin/env python3
"""
利用 macOS Xcode 自带的 `xcrun swift-demangle`，将 NoctraCompat.o 导出的真实 Swift 符号
精确一对一映射到 required_symbols.txt 中的 Apple iOS 17+ 符号名，生成 ld -alias_list 文件。
"""
import re
import subprocess
import sys
from pathlib import Path

# NoctraCompat 兼容类型 -> Apple 原生模块.类型名映射（按长度降序，避免前缀误替换）
TYPE_MAP = [
    # iOS 16.0 没有的 ActivityKit 替身（CompatActivityKit16.swift）；CompatActivity 是其余几个的前缀，必须排在最后
    ("NoctraCompat.CompatActivityAuthorizationInfo", "ActivityKit.ActivityAuthorizationInfo"),
    ("NoctraCompat.CompatActivityUIDismissalPolicy", "ActivityKit.ActivityUIDismissalPolicy"),
    ("NoctraCompat.CompatActivityAttributes", "ActivityKit.ActivityAttributes"),
    ("NoctraCompat.CompatAlertConfiguration", "ActivityKit.AlertConfiguration"),
    ("NoctraCompat.CompatActivityContent", "ActivityKit.ActivityContent"),
    ("NoctraCompat.CompatActivityState", "ActivityKit.ActivityState"),
    ("NoctraCompat.CompatPushType", "ActivityKit.PushType"),
    ("NoctraCompat.CompatActivity", "ActivityKit.Activity"),
    # iOS 18 Foundation 日期格式（CompatFormat18.swift）
    ("NoctraCompat.CompatAnchoredRelativeFormatStyle", "Foundation.Date.AnchoredRelativeFormatStyle"),
    ("NoctraCompat.CompatDateFormatStyleAttributed", "Foundation.Date.FormatStyle.Attributed"),
    # iOS 17/18 Swift Charts（CompatCharts17.swift）
    ("NoctraCompat.CompatAnnotationOverflowResolution", "Charts.AnnotationOverflowResolution"),
    ("NoctraCompat.CompatBuilderTuple", "Charts.BuilderTuple"),
    ("NoctraCompat.CompatSectorMark", "Charts.SectorMark"),
    # iOS 17 地图接口（CompatMapKit17.swift）；更长的名字必须排在前面
    ("NoctraCompat.CompatMapCameraUpdateFrequency", "_MapKit_SwiftUI.MapCameraUpdateFrequency"),
    ("NoctraCompat.CompatPointOfInterestCategories", "_MapKit_SwiftUI.PointOfInterestCategories"),
    ("NoctraCompat.CompatMapCameraUpdateContext", "_MapKit_SwiftUI.MapCameraUpdateContext"),
    ("NoctraCompat.CompatMapCameraPosition", "_MapKit_SwiftUI.MapCameraPosition"),
    ("NoctraCompat.CompatMapCameraBounds", "_MapKit_SwiftUI.MapCameraBounds"),
    ("NoctraCompat.CompatTupleMapContent", "_MapKit_SwiftUI.TupleMapContent"),
    ("NoctraCompat.CompatMapContentView", "_MapKit_SwiftUI.MapContentView"),
    ("NoctraCompat.CompatUserAnnotation", "_MapKit_SwiftUI.UserAnnotation"),
    ("NoctraCompat.CompatMapContent", "_MapKit_SwiftUI.MapContent"),
    ("NoctraCompat.CompatMapPolyline", "_MapKit_SwiftUI.MapPolyline"),
    ("NoctraCompat.CompatAnnotation", "_MapKit_SwiftUI.Annotation"),
    ("NoctraCompat.CompatMapCamera", "_MapKit_SwiftUI.MapCamera"),
    ("NoctraCompat.CompatMapStyle", "_MapKit_SwiftUI.MapStyle"),
    ("NoctraCompat.CompatMap", "_MapKit_SwiftUI.Map"),
    ("NoctraCompat.CompatASAuthorizationPublicKeyCredentialPRFAssertionInput", "AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFAssertionInput"),
    ("NoctraCompat.CompatASAuthorizationPublicKeyCredentialPRFRegistrationInput", "AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFRegistrationInput"),
    ("NoctraCompat.CompatASAuthorizationPublicKeyCredentialPRFRegistrationOutput", "AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFRegistrationOutput"),
    ("NoctraCompat.CompatAnnouncementPriorityAttribute", "(extension in Accessibility):Foundation.AttributeScopes.AccessibilityAttributes.AnnouncementPriorityAttribute"),
    ("NoctraCompat.CompatIntentParameterDependency", "AppIntents.IntentParameterDependency"),
    ("NoctraCompat.CompatIntentProjection", "AppIntents.IntentProjection"),
    ("NoctraCompat.Compat_IntentValueRepresentable", "AppIntents._IntentValueRepresentable"),
    ("NoctraCompat.CompatFinanceAuthorizationStatus", "FinanceKit.AuthorizationStatus"),
    ("NoctraCompat.CompatFinanceStore", "FinanceKit.FinanceStore"),
    ("NoctraCompat.CompatPurchaseIntent", "StoreKit.PurchaseIntent"),
    ("NoctraCompat.CompatTransactionReason", "StoreKit.Transaction.Reason"),
    ("NoctraCompat.CompatIndexedEntity", "AppIntents.IndexedEntity"),
    ("NoctraCompat.CompatAssistantSchemaIntent", "AppIntents.AssistantSchemaIntent"),
    ("NoctraCompat.CompatAssistantSchemaEntity", "AppIntents.AssistantSchemaEntity"),
    ("NoctraCompat.CompatAssistantSchemaEnum", "AppIntents.AssistantSchemaEnum"),
    ("NoctraCompat.CompatAssistantIntent", "AppIntents.AssistantIntent"),
    ("NoctraCompat.CompatAssistantEntity", "AppIntents.AssistantEntity"),
    ("NoctraCompat.CompatAssistantEnum", "AppIntents.AssistantEnum"),
    ("NoctraCompat.CompatAudioRecordingIntent", "AppIntents.AudioRecordingIntent"),
    ("NoctraCompat.CompatLiveActivityIntent", "AppIntents.LiveActivityIntent"),
    ("NoctraCompat.CompatControlConfigurationIntent", "AppIntents.ControlConfigurationIntent"),
    ("NoctraCompat.CompatForegroundContinuableIntent", "AppIntents.ForegroundContinuableIntent"),
    ("NoctraCompat.CompatUITraitBridgedEnvironmentKey", "SwiftUI.UITraitBridgedEnvironmentKey"),
    ("NoctraCompat.CompatControlCenter", "WidgetKit.ControlCenter"),
    ("NoctraCompat.CompatControlInfo", "WidgetKit.ControlInfo"),
    ("NoctraCompat.CompatAppDistributor", "MarketplaceKit.AppDistributor"),
    ("NoctraCompat.CompatAccessibilityAnnouncement", "Accessibility.AccessibilityNotification.Announcement"),
    ("NoctraCompat.Compat_AccessibilityNotifications", "Accessibility._AccessibilityNotifications"),
    ("NoctraCompat.CompatImageDynamicRange", "SwiftUI.Image.DynamicRange"),
    ("NoctraCompat.CompatKeyEquivalentBox", "SwiftUI.KeyEquivalent"),
    ("NoctraCompat.CompatColorResource", "DeveloperToolsSupport.ColorResource"),
    ("NoctraCompat.CompatImageResource", "DeveloperToolsSupport.ImageResource"),
    ("NoctraCompat.CompatSerialQueueAttributes", "(extension in Dispatch):__C.OS_dispatch_queue_serial.Attributes"),
    ("NoctraCompat.CompatDiscontiguousSlice", "Swift.DiscontiguousSlice"),
    ("NoctraCompat.CompatRangeSet", "Swift.RangeSet"),
    ("NoctraCompat.CompatSyncCell", "Synchronization._Cell"),
    ("NoctraCompat.CompatMutex", "Synchronization.Mutex"),
    ("NoctraCompat.CompatUITraitPreferredContentSizeCategory", "UIKit.UITraitPreferredContentSizeCategory"),
    ("NoctraCompat.CompatDisplayRepresentationImageDisplayStyle", "AppIntents.DisplayRepresentation.Image.DisplayStyle"),
    ("NoctraCompat.CompatViewAlignedScrollTargetBehavior", "SwiftUI.ViewAlignedScrollTargetBehavior"),
    ("NoctraCompat.CompatUIContentUnavailableConfiguration", "UIKit.UIContentUnavailableConfiguration"),
    ("NoctraCompat.CompatUISymbolEffectCompletionContext", "UIKit.UISymbolEffectCompletionContext"),
    ("NoctraCompat.CompatContainerBackgroundPlacement", "SwiftUI.ContainerBackgroundPlacement"),
    ("NoctraCompat.Compat_IndefiniteSymbolEffectModifier", "SwiftUI._IndefiniteSymbolEffectModifier"),
    ("NoctraCompat.CompatScrollTransitionConfiguration", "SwiftUI.ScrollTransitionConfiguration"),
    ("NoctraCompat.CompatScrollTargetBehaviorContext", "SwiftUI.ScrollTargetBehaviorContext"),
    ("NoctraCompat.CompatKeyframeTrackContentBuilder", "SwiftUI.KeyframeTrackContentBuilder"),
    ("NoctraCompat.CompatAnimationCompletionCriteria", "SwiftUI.AnimationCompletionCriteria"),
    ("NoctraCompat.CompatContentTransitionSymbolEffect", "Symbols.ContentTransitionSymbolEffect"),
    ("NoctraCompat.CompatUITraitAccessibilityContrast", "UIKit.UITraitAccessibilityContrast"),
    ("NoctraCompat.CompatAppIntentTimelineProvider", "WidgetKit.AppIntentTimelineProvider"),
    ("NoctraCompat.CompatWidgetConfigurationIntent", "AppIntents.WidgetConfigurationIntent"),
    ("NoctraCompat.CompatUITraitUserInterfaceStyle", "UIKit.UITraitUserInterfaceStyle"),
    ("NoctraCompat.CompatUITraitChangeRegistration", "__C.UITraitChangeRegistration"),
    ("NoctraCompat.CompatTipUIPopoverViewController", "TipKit.TipUIPopoverViewController"),
    ("NoctraCompat.CompatPagingScrollTargetBehavior", "SwiftUI.PagingScrollTargetBehavior"),
    ("NoctraCompat.Compat_TextRendererViewModifier", "SwiftUI._TextRendererViewModifier"),
    ("NoctraCompat.CompatUITraitHorizontalSizeClass", "UIKit.UITraitHorizontalSizeClass"),
    ("NoctraCompat.CompatSymbolEffectConfiguration", "Symbols.SymbolEffectConfiguration"),
    ("NoctraCompat.CompatAppIntentRecommendation", "WidgetKit.AppIntentRecommendation"),
    ("NoctraCompat.CompatUIContentUnavailableView", "__C.UIContentUnavailableView"),
    ("NoctraCompat.CompatAppIntentConfiguration", "WidgetKit.AppIntentConfiguration"),
    ("NoctraCompat.CompatUITraitSceneCaptureState", "UIKit.UITraitSceneCaptureState"),
    ("NoctraCompat.CompatContentUnavailableView", "SwiftUI.ContentUnavailableView"),
    ("NoctraCompat.CompatPlaceholderContentView", "SwiftUI.PlaceholderContentView"),
    ("NoctraCompat.CompatContentMarginPlacement", "SwiftUI.ContentMarginPlacement"),
    ("NoctraCompat.CompatObservationRegistrar", "Observation.ObservationRegistrar"),
    ("NoctraCompat.CompatScrollTransitionPhase", "SwiftUI.ScrollTransitionPhase"),
    ("NoctraCompat.CompatCoordinateSpaceProtocol", "SwiftUI.CoordinateSpaceProtocol"),
    ("NoctraCompat.CompatGlobalCoordinateSpace", "SwiftUI.GlobalCoordinateSpace"),
    ("NoctraCompat.CompatLocalCoordinateSpace", "SwiftUI.LocalCoordinateSpace"),
    ("NoctraCompat.CompatNamedCoordinateSpace", "SwiftUI.NamedCoordinateSpace"),
    ("NoctraCompat.CompatStrokeBorderShapeView", "SwiftUI.StrokeBorderShapeView"),
    ("NoctraCompat.CompatScrollTargetBehavior", "SwiftUI.ScrollTargetBehavior"),
    ("NoctraCompat.CompatScrollBounceBehavior", "SwiftUI.ScrollBounceBehavior"),
    ("NoctraCompat.CompatKeyframeTrackContent", "SwiftUI.KeyframeTrackContent"),
    ("NoctraCompat.Compat_GeometryGroupEffect", "SwiftUI._GeometryGroupEffect"),
    ("NoctraCompat.CompatDiscreteSymbolEffect", "Symbols.DiscreteSymbolEffect"),
    ("NoctraCompat.CompatCKSyncEngineDelegate", "CloudKit.CKSyncEngineDelegate"),
    ("NoctraCompat.CompatLanguageAvailability", "Translation.LanguageAvailability"),
    ("NoctraCompat.CompatAudioPlaybackIntent", "AppIntents.AudioPlaybackIntent"),
    ("NoctraCompat.CompatReplaceSymbolEffect", "Symbols.ReplaceSymbolEffect"),
    ("NoctraCompat.CompatSymbolEffectOptions", "Symbols.SymbolEffectOptions"),
    ("NoctraCompat.CompatUITraitDisplayScale", "UIKit.UITraitDisplayScale"),
    ("NoctraCompat.CompatTranslationSession", "Translation.TranslationSession"),
    ("NoctraCompat.CompatBounceSymbolEffect", "Symbols.BounceSymbolEffect"),
    ("NoctraCompat.CompatPulseSymbolEffect", "Symbols.PulseSymbolEffect"),
    ("NoctraCompat.CompatEmptyVisualEffect", "SwiftUI.EmptyVisualEffect"),
    ("NoctraCompat.CompatIdentityTransition", "SwiftUI.IdentityTransition"),
    ("NoctraCompat.CompatKeyframeTimeline", "SwiftUI.KeyframeTimeline"),
    ("NoctraCompat.CompatProxyConfiguration", "Network.ProxyConfiguration"),
    ("NoctraCompat.CompatOpacityTransition", "SwiftUI.OpacityTransition"),
    ("NoctraCompat.CompatOffsetTransition", "SwiftUI.OffsetTransition"),
    ("NoctraCompat.CompatKeyframesBuilder", "SwiftUI.KeyframesBuilder"),
    ("NoctraCompat.CompatUITraitDefinition", "UIKit.UITraitDefinition"),
    ("NoctraCompat.CompatUITraitOverrides", "UIKit.UITraitOverrides"),
    ("NoctraCompat.CompatSensoryFeedback", "SwiftUI.SensoryFeedback"),
    ("NoctraCompat.CompatStrokeShapeView", "SwiftUI.StrokeShapeView"),
    ("NoctraCompat.CompatScaleTransition", "SwiftUI.ScaleTransition"),
    ("NoctraCompat.CompatUIMutableTraits", "UIKit.UIMutableTraits"),
    ("NoctraCompat.CompatShaderFunction", "SwiftUI.ShaderFunction"),
    ("NoctraCompat.CompatMagnifyGesture", "SwiftUI.MagnifyGesture"),
    ("NoctraCompat.CompatMoveTransition", "SwiftUI.MoveTransition"),
    ("NoctraCompat.CompatLinearKeyframe", "SwiftUI.LinearKeyframe"),
    ("NoctraCompat.CompatSpringKeyframe", "SwiftUI.SpringKeyframe"),
    ("NoctraCompat.CompatTextLayoutKey", "SwiftUI.Text.LayoutKey"),
    ("NoctraCompat.CompatTextAttribute", "SwiftUI.TextAttribute"),
    ("NoctraCompat.CompatKeyframeTrack", "SwiftUI.KeyframeTrack"),
    ("NoctraCompat.CompatCubicKeyframe", "SwiftUI.CubicKeyframe"),
    ("NoctraCompat.CompatShaderLibrary", "SwiftUI.ShaderLibrary"),
    ("NoctraCompat.CompatColorResolved", "SwiftUI.Color.Resolved"),
    ("NoctraCompat.CompatTextRenderer", "SwiftUI.TextRenderer"),
    ("NoctraCompat.CompatMoveKeyframe", "SwiftUI.MoveKeyframe"),
    ("NoctraCompat.CompatCKSyncEngine", "CloudKit.CKSyncEngine"),
    ("NoctraCompat.CompatScrollTarget", "SwiftUI.ScrollTarget"),
    ("NoctraCompat.CompatVisualEffect", "SwiftUI.VisualEffect"),
    ("NoctraCompat.CompatSymbolEffect", "Symbols.SymbolEffect"),
    ("NoctraCompat.CompatTextLayout", "SwiftUI.Text.Layout"),
    ("NoctraCompat.CompatObservable", "Observation.Observable"),
    ("NoctraCompat.CompatTransition", "SwiftUI.Transition"),
    ("NoctraCompat.CompatLazyState", "SwiftUI.LazyState"),
    ("NoctraCompat.CompatKeyframes", "SwiftUI.Keyframes"),
    ("NoctraCompat.CompatTipOption", "TipKit.TipOption"),
    ("NoctraCompat.CompatUnitCurve", "SwiftUI.UnitCurve"),
    ("NoctraCompat.CompatBindable", "SwiftUI.Bindable"),
    ("NoctraCompat.CompatShader", "SwiftUI.Shader"),
    ("NoctraCompat.CompatSpring", "SwiftUI.Spring"),
    ("NoctraCompat.CompatTips", "TipKit.Tips"),
    ("NoctraCompat.CompatTip", "TipKit.Tip"),
    ("NoctraCompat.CompatUITrait", "UIKit.UITrait"),
    ("NoctraCompat.CompatAutomaticSymbolEffect", "Symbols.AutomaticSymbolEffect"),
]

# 方法/标签还原规则
NAME_FIXUPS = [
    # ActivityKit 替身的协议遵循归 ActivityKit（须在末尾通用的 in SwiftUI 规则之前）
    ("ActivityKit.Activity<A>.ActivityStateUpdates.Iterator : Swift.AsyncIteratorProtocol in NoctraCompat", "ActivityKit.Activity<A>.ActivityStateUpdates.Iterator : Swift.AsyncIteratorProtocol in ActivityKit"),
    ("ActivityKit.Activity<A>.ContentUpdates.Iterator : Swift.AsyncIteratorProtocol in NoctraCompat", "ActivityKit.Activity<A>.ContentUpdates.Iterator : Swift.AsyncIteratorProtocol in ActivityKit"),
    ("ActivityKit.Activity<A>.PushTokenUpdates.Iterator : Swift.AsyncIteratorProtocol in NoctraCompat", "ActivityKit.Activity<A>.PushTokenUpdates.Iterator : Swift.AsyncIteratorProtocol in ActivityKit"),
    ("ActivityKit.Activity<A>.PushTokenUpdates : Swift.AsyncSequence in NoctraCompat", "ActivityKit.Activity<A>.PushTokenUpdates : Swift.AsyncSequence in ActivityKit"),
    ("ActivityKit.ActivityAuthorizationInfo.ActivityEnablementUpdates.Iterator : Swift.AsyncIteratorProtocol in NoctraCompat", "ActivityKit.ActivityAuthorizationInfo.ActivityEnablementUpdates.Iterator : Swift.AsyncIteratorProtocol in ActivityKit"),
    ("ActivityKit.ActivityState : Swift.Equatable in NoctraCompat", "ActivityKit.ActivityState : Swift.Equatable in ActivityKit"),
    # Foundation 日期格式：属性在类型本身上，一致性归 Foundation
    ("(extension in NoctraCompat):Foundation.Date.FormatStyle._c_attributedStyle", "Foundation.Date.FormatStyle.attributedStyle"),
    ("Foundation.Date.AnchoredRelativeFormatStyle : Foundation.FormatStyle in NoctraCompat", "Foundation.Date.AnchoredRelativeFormatStyle : Foundation.FormatStyle in Foundation"),
    ("Foundation.Date.FormatStyle.Attributed : Foundation.FormatStyle in NoctraCompat", "Foundation.Date.FormatStyle.Attributed : Foundation.FormatStyle in Foundation"),
    # Swift Charts：ChartProxy 的新成员属于类型本身；ChartContent 扩展方法与 SectorMark 一致性归 Charts
    ("(extension in NoctraCompat):Charts.ChartProxy.", "Charts.ChartProxy."),
    ("(extension in NoctraCompat):Charts.ChartContent.", "(extension in Charts):Charts.ChartContent."),
    (" : Charts.ChartContent in NoctraCompat", " : Charts.ChartContent in Charts"),
    # 地图接口：扩展归属与遵循所在模块是 _MapKit_SwiftUI（须在通用 SwiftUI 规则之前）
    ("(extension in NoctraCompat):_MapKit_SwiftUI.MapContent.", "(extension in _MapKit_SwiftUI):_MapKit_SwiftUI.MapContent."),
    ("(extension in NoctraCompat):SwiftUI.View._c_mapStyle", "(extension in _MapKit_SwiftUI):SwiftUI.View.mapStyle"),
    ("(extension in NoctraCompat):SwiftUI.View._c_onMapCameraChange", "(extension in _MapKit_SwiftUI):SwiftUI.View.onMapCameraChange"),
    ("(extension in NoctraCompat):SwiftUI.ForEach< where C: _MapKit_SwiftUI.MapContent>", "(extension in _MapKit_SwiftUI):SwiftUI.ForEach< where C: _MapKit_SwiftUI.MapContent>"),
    (" : _MapKit_SwiftUI.MapContent in NoctraCompat", " : _MapKit_SwiftUI.MapContent in _MapKit_SwiftUI"),
    ("_MapKit_SwiftUI.MapCameraPosition : Swift.Equatable in NoctraCompat", "_MapKit_SwiftUI.MapCameraPosition : Swift.Equatable in _MapKit_SwiftUI"),
    ("_MapKit_SwiftUI.Map<A> : SwiftUI.View in NoctraCompat", "_MapKit_SwiftUI.Map<A> : SwiftUI.View in _MapKit_SwiftUI"),
    (": Foundation.AttributedStringKey in NoctraCompat", ": Foundation.AttributedStringKey in Accessibility"),
    ("_c_observableWrappedValue:", "wrappedValue:"),
    ("(extension in NoctraCompat):Swift.Collection.", "(extension in Swift):Swift.Collection."),
    ("_c__insert", "_insert"),
    ("_c__ranges", "_ranges"),
    ("_c_minimumDistance:", "minimumDistance:"),
    ("_c__characters:", "_characters:"),
    ("_c_transition:", ""),
    ("_c_string:", "string:"),
    ("_c_count:", "count:"),
    ("_c_title:", "title:"),
    ("_c_intent:", "intent:"),
    ("_c_named:", "named:"),
    ("_c_onChange2", "onChange"),
    ("_c_onChange0", "onChange"),
    ("NoctraCompat._c_withAnimation", "SwiftUI.withAnimation"),
    ("(extension in NoctraCompat):SwiftUI.View._c_translationTask", "(extension in _Translation_SwiftUI):SwiftUI.View.translationTask"),
    ("._c_", "."),
    ("(extension in NoctraCompat):SwiftUI.", "(extension in SwiftUI):SwiftUI."),
    ("(extension in NoctraCompat):Foundation.", "(extension in Foundation):Foundation."),
    ("(extension in NoctraCompat):CoreTransferable.", "(extension in CoreTransferable):CoreTransferable."),
    ("(extension in NoctraCompat):AppIntents.", "(extension in AppIntents):AppIntents."),
    ("(extension in NoctraCompat):WidgetKit.", "(extension in WidgetKit):WidgetKit."),
    ("(extension in NoctraCompat):__C.NSURLSessionConfiguration.", "(extension in Network):__C.NSURLSessionConfiguration."),
    ("(extension in NoctraCompat):__C.UIPresentationController.", "(extension in UIKit):__C.UIPresentationController."),
    ("(extension in NoctraCompat):__C.UITraitCollection.", "(extension in UIKit):__C.UITraitCollection."),
    ("(extension in NoctraCompat):__C.UIWindowScene.", "(extension in UIKit):__C.UIWindowScene."),
    ("(extension in NoctraCompat):UIKit.", "(extension in UIKit):UIKit."),
    ("(extension in NoctraCompat):__C.UIViewController.", "(extension in UIKit):__C.UIViewController."),
    ("(extension in NoctraCompat):__C.UIImageView.", "(extension in UIKit):__C.UIImageView."),
    ("(extension in NoctraCompat):__C.UIView.", "(extension in UIKit):__C.UIView."),
    ("(extension in NoctraCompat):__C.UIAction.", "(extension in UIKit):__C.UIAction."),
    ("(extension in NoctraCompat):Swift.String.", "(extension in Foundation):Swift.String."),
    ("(extension in NoctraCompat):Swift.AsyncThrowingStream.", "Swift.AsyncThrowingStream."),
    ("(extension in NoctraCompat):Swift.AsyncStream.", "Swift.AsyncStream."),
    ("(extension in NoctraCompat):_Concurrency.SerialExecutor.", "(extension in Swift):Swift.SerialExecutor."),
    ("(extension in NoctraCompat):Swift.SerialExecutor.", "(extension in Swift):Swift.SerialExecutor."),
    ("(extension in NoctraCompat):_Concurrency.", "(extension in _Concurrency):_Concurrency."),
    (" in NoctraCompat", " in SwiftUI"),
]


# 无法靠文本替换对上的少数符号：目标符号的 demangle 名 -> 兼容库里对应符号的 demangle 名（逐字）。
# iOS 17 Charts.BuilderTuple 用参数包，兼容库用单参数 CompatBuilderTuple<T>（T 为元组，打包时把类型名里的参数包改写成元组）。
EXPLICIT_PAIRS = {
    "protocol conformance descriptor for SwiftUI.ButtonBorderShape : SwiftUI.Shape in SwiftUI":
        "protocol conformance descriptor for NoctraCompat.CompatButtonBorderShapeAsShape : SwiftUI.Shape in NoctraCompat",
    "protocol conformance descriptor for <each A where A: Charts.ChartContent> Charts.BuilderTuple<Pack{repeat A}> : Charts.ChartContent in Charts":
        "protocol conformance descriptor for NoctraCompat.CompatBuilderTuple<A> : Charts.ChartContent in NoctraCompat",
    "protocol conformance descriptor for <each A where A: Charts.AxisContent> Charts.BuilderTuple<Pack{repeat A}> : Charts.AxisContent in Charts":
        "protocol conformance descriptor for NoctraCompat.CompatBuilderTuple<A> : Charts.AxisContent in NoctraCompat",
    "protocol conformance descriptor for <each A where A: Charts.AxisMark> Charts.BuilderTuple<Pack{repeat A}> : Charts.AxisMark in Charts":
        "protocol conformance descriptor for NoctraCompat.CompatBuilderTuple<A> : Charts.AxisMark in NoctraCompat",
}


def batch_demangle(syms):
    if not syms:
        return {}
    proc = subprocess.run(
        ["xcrun", "swift-demangle"],
        input="\n".join(syms) + "\n",
        capture_output=True,
        text=True,
        check=True,
    )
    out = proc.stdout.splitlines()
    return dict(zip(syms, out))


def normalize_demangled(s: str) -> str:
    # 去掉末尾修饰差异（如 @Sendable / 泛型名统一等）前先做精确替换
    for src, dst in TYPE_MAP:
        s = s.replace(src, dst)
    # 其余 CompatXxx 默认对应 SwiftUI.Xxx
    s = re.sub(r"NoctraCompat\.Compat(?=[A-Z_])", "SwiftUI.", s)
    for src, dst in NAME_FIXUPS:
        s = s.replace(src, dst)
    # 地图内容协议是兼容库自己的协议，其扩展方法反解后不带“(extension in ...)”前缀，补上苹果的归属模块
    s = re.sub(r"(?<!\):)_MapKit_SwiftUI\.MapContent\.(tag|stroke)<", r"(extension in _MapKit_SwiftUI):_MapKit_SwiftUI.MapContent.\1<", s)
    # 兼容 SwiftUI/UIKit/Network/Symbols 扩展上下文差异
    s = re.sub(r"\(extension in NoctraCompat\):([A-Za-z0-9_]+)\.", r"(extension in \1):\1.", s)
    # 某些 conformance 描述符里出现 "NoctraCompat." 剩余前缀
    s = s.replace("NoctraCompat.", "SwiftUI.")
    # 消除多余空格
    s = re.sub(r"\s+", " ", s).strip()
    return s


def canonical_loose(s: str) -> str:
    """宽松归一化：忽略 @Sendable / 静态修饰与模块扩展归属差异，仅用于辅助匹配同类符号"""
    s = normalize_demangled(s)
    s = s.replace("@Swift.Sendable ", "").replace("@Sendable ", "")
    s = s.replace("(extension in SwiftUI):", "")
    s = s.replace("(extension in UIKit):", "")
    s = s.replace("(extension in Network):", "")
    s = s.replace("(extension in Foundation):", "")
    s = s.replace("(extension in CoreTransferable):", "")
    s = s.replace("(extension in TipKit):", "")
    s = s.replace("(extension in CloudKit):", "")
    s = s.replace("(extension in _Concurrency):", "")
    s = s.replace("(extension in _Translation_SwiftUI):", "")
    s = s.replace("(extension in Translation):", "")
    s = s.replace("(extension in WidgetKit):", "")
    s = s.replace("(extension in AppIntents):", "")
    s = s.replace("(extension in _AppIntents_SwiftUI):", "")
    s = s.replace("(extension in Vision):", "")
    # 忽略协议遵循描述符/见证表末尾的 " in <Module>" 归属模块名
    s = re.sub(r" in (SwiftUI|UIKit|Symbols|Network|Observation|NoctraCompat|Foundation|TipKit|CloudKit|_Concurrency|Translation|_Translation_SwiftUI|WidgetKit|AppIntents|_AppIntents_SwiftUI|Vision|Swift|Dispatch|DeveloperToolsSupport|Accessibility|MarketplaceKit|StoreKit|FinanceKit)$", "", s)
    s = s.replace("CoreFoundation.CGFloat", "CoreGraphics.CGFloat")
    s = s.replace("CoreFoundation.CGPoint", "CoreGraphics.CGPoint")
    s = s.replace("CoreFoundation.CGSize", "CoreGraphics.CGSize")
    s = s.replace("CoreFoundation.CGRect", "CoreGraphics.CGRect")
    s = s.replace("CoreFoundation.CGVector", "CoreGraphics.CGVector")
    s = s.replace("CoreFoundation.CGColor", "CoreGraphics.CGColor")
    return s


def nm_defined(obj_paths):
    syms = set()
    for p in obj_paths:
        res = subprocess.run(["nm", "-gU", str(p)], capture_output=True, text=True, check=True)
        for line in res.stdout.splitlines():
            parts = line.strip().split()
            if len(parts) >= 3:
                syms.add(parts[-1])
    return syms


DATA_SUFFIX = ("Mn", "Mp", "Mc", "WP", "QOMQ", "Tq", "Tl", "Tn", "Tb", "MV", "WC", "WV")


def is_data_symbol(sym: str) -> bool:
    if sym.startswith("_$s"):
        return sym.endswith(DATA_SUFFIX) or bool(re.search(r"[VOC](N|Wl|WL|ML)$", sym))
    if sym.startswith("_OBJC_"):
        return True
    # C 常量：_kXxx、_UIXxx、_AVXxxKey、_AVXxxNotification
    return bool(re.match(r"_(k[A-Z]|UI(AccessibilityTrait|Menu|TextContentType)|AV\w+(Key|Notification)$)", sym))


def generate_fallback_asm(missing_syms, out_path: Path):
    """未实现接口的占位：函数记录名字后中止；数据置零；异步函数指针指向占位函数；字符串常量给出自身名字。"""
    L = [".section __TEXT,__cstring,cstring_literals"]
    for i, sym in enumerate(missing_syms):
        L.append(f'L_fb_{i}: .asciz "{sym}"')
    L += [".section __TEXT,__text,regular,pure_instructions", ".p2align 2"]
    funcs, asyncs, datas, strs, classes = [], [], [], [], []
    for i, sym in enumerate(missing_syms):
        if sym.startswith("_OBJC_CLASS_$_"):
            classes.append(sym[len("_OBJC_CLASS_$_"):])
        elif sym.startswith("_OBJC_"):
            continue
        elif sym.endswith("Tu") and sym.startswith("_$s"):
            asyncs.append((i, sym))
        elif is_data_symbol(sym):
            (datas if sym.startswith("_$s") else strs).append((i, sym))
        else:
            funcs.append((i, sym))
    SAFE_ZERO = ("_layoutOptions", "layoutDirectionBehavior", "_makeLayoutView", "_makeC4View")
    for i, sym in [f for f in funcs if any(k in f[1] for k in SAFE_ZERO)]:
        L += [f".globl {sym}", ".p2align 2", f"{sym}:", "    mov x0, #0", "    ret"]
    funcs = [f for f in funcs if not any(k in f[1] for k in SAFE_ZERO)]
    for i, sym in funcs:
        L += [f".globl {sym}", ".p2align 2", f"{sym}:", f"    adrp x0, L_fb_{i}@PAGE",
              f"    add  x0, x0, L_fb_{i}@PAGEOFF", "    b _ios16compat_missing"]
    for i, sym in asyncs:
        L += [".p2align 2", f"L_async_{i}:", f"    adrp x0, L_fb_{i}@PAGE",
              f"    add  x0, x0, L_fb_{i}@PAGEOFF", "    b _ios16compat_missing"]
    if asyncs:
        L += [".section __TEXT,__const", ".p2align 3"]
        for i, sym in asyncs:
            L += [f".globl {sym}", ".p2align 3", f"{sym}:", f"    .long L_async_{i} - {sym}", "    .long 64"]
    L += [".section __DATA,__data", ".p2align 3"]
    for i, sym in datas:
        L += [f".globl {sym}", ".p2align 3", f"{sym}:", "    .space 256, 0"]
    for i, sym in strs:
        n = len(sym) - 1
        L += [".section __TEXT,__cstring,cstring_literals", f"L_cs_{i}: .asciz \"{sym[1:]}\"",
              ".section __DATA,__cfstring", ".p2align 3", f"L_cf_{i}:",
              "    .quad ___CFConstantStringClassReference", "    .long 1992", "    .long 0",
              f"    .quad L_cs_{i}", f"    .quad {n}",
              ".section __DATA,__data", f".globl {sym}", ".p2align 3", f"{sym}:", f"    .quad L_cf_{i}"]
    # 占位系统类：继承 NSObject 的空类
    for c in classes:
        L += [".section __TEXT,__objc_classname,cstring_literals", f"L_cn_{c}: .asciz \"Compat_{c}\"",
              ".section __DATA,__objc_const", ".p2align 3",
              f"L_mro_{c}:", "    .long 129", "    .long 40", "    .long 40", "    .long 0", "    .quad 0",
              f"    .quad L_cn_{c}", "    .quad 0", "    .quad 0", "    .quad 0", "    .quad 0", "    .quad 0",
              f"L_cro_{c}:", "    .long 128", "    .long 8", "    .long 8", "    .long 0", "    .quad 0",
              f"    .quad L_cn_{c}", "    .quad 0", "    .quad 0", "    .quad 0", "    .quad 0", "    .quad 0",
              ".section __DATA,__objc_data", ".p2align 3",
              f".globl _OBJC_METACLASS_$_{c}", f"_OBJC_METACLASS_$_{c}:",
              "    .quad _OBJC_METACLASS_$_NSObject", "    .quad _OBJC_METACLASS_$_NSObject",
              "    .quad __objc_empty_cache", "    .quad 0", f"    .quad L_mro_{c}",
              f".globl _OBJC_CLASS_$_{c}", f"_OBJC_CLASS_$_{c}:",
              f"    .quad _OBJC_METACLASS_$_{c}", "    .quad _OBJC_CLASS_$_NSObject",
              "    .quad __objc_empty_cache", "    .quad 0", f"    .quad L_cro_{c}",
              ".section __DATA,__objc_classlist,regular,no_dead_strip", ".p2align 3",
              f"    .quad _OBJC_CLASS_$_{c}"]
    out_path.write_text("\n".join(L) + "\n", encoding="utf-8")


def main():
    req_file = Path(sys.argv[1])
    c_objs = [Path(p) for p in sys.argv[2].split(",") if p]
    swift_objs = [Path(p) for p in sys.argv[3].split(",") if p]
    out_alias = Path(sys.argv[4])
    out_fallback = Path(sys.argv[5])
    out_report = Path(sys.argv[6])

    required = [l.strip() for l in req_file.read_text(encoding="utf-8").splitlines() if l.strip()]
    c_defined = nm_defined(c_objs)
    swift_defined = sorted(nm_defined(swift_objs))

    print(f"目标符号总数: {len(required)}")
    print(f"C/ASM 直接导出符号数: {len(c_defined)}")
    print(f"Swift 对象导出符号数: {len(swift_defined)}")

    # 1. C/ASM 已直接覆盖
    # Swift 里用 @_silgen_name / @objc 直接以系统符号名定义的也算直接覆盖
    direct = set(c_defined) | set(swift_defined)
    direct_hit = [s for s in required if s in direct]
    need_swift = [s for s in required if s not in direct]

    # 2. 对 Swift 导出符号和剩余目标符号批量 demangle
    dem_swift = batch_demangle(swift_defined)
    dem_req = batch_demangle(need_swift)

    # 建精确索引与宽松索引
    exact_index = {}
    loose_index = {}
    for sym, dem in dem_swift.items():
        n = normalize_demangled(dem)
        exact_index.setdefault(n, []).append(sym)
        l = canonical_loose(dem)
        loose_index.setdefault(l, []).append(sym)

    explicit_index = {dem: sym for sym, dem in dem_swift.items() if dem in EXPLICIT_PAIRS.values()}
    aliases = []
    matched_exact = []
    matched_loose = []
    unmatched = []

    for tgt in need_swift:
        tdem = dem_req[tgt]
        tnorm = normalize_demangled(tdem)
        tloose = canonical_loose(tdem)

        src = None
        if tdem in EXPLICIT_PAIRS and EXPLICIT_PAIRS[tdem] in explicit_index:
            src = explicit_index[EXPLICIT_PAIRS[tdem]]
            matched_exact.append((tgt, src, tdem))
        elif tnorm in exact_index:
            src = exact_index[tnorm][0]
            matched_exact.append((tgt, src, tdem))
        elif tloose in loose_index:
            src = loose_index[tloose][0]
            matched_loose.append((tgt, src, tdem))
        else:
            unmatched.append((tgt, tdem, tloose))

        if src and src != tgt:
            aliases.append((src, tgt))

    # 写 ld -alias_list 文件（每行: <已有符号> <新别名符号>）
    out_alias.write_text(
        "".join(f"{src} {tgt}\n" for src, tgt in aliases),
        encoding="utf-8",
    )

    # 为极少数未匹配项生成安全兜底汇编
    generate_fallback_asm([u[0] for u in unmatched], out_fallback)

    # 写详细中文报告
    rep = []
    rep.append(f"=== NoctraCompat 符号覆盖报告 ===")
    rep.append(f"目标符号总数: {len(required)}")
    rep.append(f"  [1] C/ASM 原生垫片直接覆盖 : {len(direct_hit)}")
    rep.append(f"  [2] Swift 真实现精确匹配   : {len(matched_exact)}")
    rep.append(f"  [3] Swift 真实现规范匹配   : {len(matched_loose)}")
    rep.append(f"  [4] 兜底占位/待补齐        : {len(unmatched)}")
    rep.append(f"真实实现覆盖率: {len(direct_hit) + len(matched_exact) + len(matched_loose)} / {len(required)}")

    if unmatched:
        rep.append("\n--- 未能自动匹配的符号（含最接近候选，方便秒修） ---")
        for tgt, tdem, tloose in unmatched:
            rep.append(f"\nTARGET : {tgt}")
            rep.append(f"DEMANG : {tdem}")
            rep.append(f"LOOSE  : {tloose}")
            # 找名字关键词相近的 Swift 源符号帮助排查
            tokens = [w for w in re.findall(r"[A-Za-z_]{4,}", tdem) if w not in ("Swift", "SwiftUI", "extension", "where", "return", "type", "descriptor", "opaque", "metadata", "accessor", "protocol", "witness", "table", "conformance", "nominal")]
            key = tokens[-1] if tokens else ""
            cands = []
            if key:
                for ssym, sdem in dem_swift.items():
                    if key.lower() in sdem.lower():
                        cands.append((ssym, canonical_loose(sdem)))
                        if len(cands) >= 3:
                            break
            for cs, cd in cands:
                rep.append(f"  CAND : {cd}  ({cs})")

    rep_text = "\n".join(rep) + "\n"
    out_report.write_text(rep_text, encoding="utf-8")
    print(rep_text)


if __name__ == "__main__":
    main()
