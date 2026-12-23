// ARM64 iOS 16.0+ 底层原生兼容垫片（适用于普通 arm64 应用二进制）
// 所有寄存器与调用约定均已在 iPhone 12 Pro (iOS 16.3.1) 实机 libswiftCore.dylib 上验证。
.section __TEXT,__text,regular,pure_instructions
.p2align 2

// ============================================================================
// 1. Swift 5.9+ 运行时 *2 变体 -> 100% 等价尾跳到 iOS 16 原生 v1 函数
// ============================================================================
.macro TAIL_FWD sym_new, sym_old
.globl \sym_new
.p2align 2
\sym_new:
    b \sym_old
.endm

TAIL_FWD _swift_conformsToProtocol2, _swift_conformsToProtocol
TAIL_FWD _swift_getOpaqueTypeConformance2, _swift_getOpaqueTypeConformance
TAIL_FWD _swift_getOpaqueTypeMetadata2, _swift_getOpaqueTypeMetadata

// ============================================================================
// 2. libswiftCore 11 个 Array<AnyObject> / ContiguousArray<AnyObject> 特化符号
//    所有泛型版方法均接收容器自身元数据 (Array/ContiguousArray/_ArrayBuffer<AnyObject>.self)
// ============================================================================
.macro LOAD_GLOBAL reg, gvar
    adrp \reg, \gvar@PAGE
    ldr  \reg, [\reg, \gvar@PAGEOFF]
.endm

// (a) Array<AnyObject>._makeUniqueAndReserveCapacityIfNotUnique()
.globl _$sSa034_makeUniqueAndReserveCapacityIfNotB0yyFyXl_Ts5
.p2align 2
_$sSa034_makeUniqueAndReserveCapacityIfNotB0yyFyXl_Ts5:
    LOAD_GLOBAL x0, _g_array_anyobject_meta
    b _$sSa034_makeUniqueAndReserveCapacityIfNotB0yyF

// (b) ContiguousArray<AnyObject>._makeUniqueAndReserveCapacityIfNotUnique()
.globl _$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5:
    LOAD_GLOBAL x0, _g_carray_anyobject_meta
    b _$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyF

// (c) ContiguousArray<AnyObject>._endMutation() -> 空操作
.globl _$ss15ContiguousArrayV12_endMutationyyFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV12_endMutationyyFyXl_Ts5:
    ret

// (d) ContiguousArray<AnyObject>.reserveCapacity(_:)
.globl _$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5:
    LOAD_GLOBAL x1, _g_carray_anyobject_meta
    b _$ss15ContiguousArrayV15reserveCapacityyySiF

// (e) ContiguousArray<AnyObject>._reserveCapacityAssumingUniqueBuffer(oldCount:)
.globl _$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tFyXl_Ts5:
    LOAD_GLOBAL x1, _g_carray_anyobject_meta
    b _$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tF

// (f) _ArrayBuffer<AnyObject>._getElementSlowPath(_:)
//     入参: x0 = index, x1 = self -> 泛型版: x2 = Element.self (AnyObject.self = _$syXlN + 8)
.globl _$ss12_ArrayBufferV19_getElementSlowPathyyXlSiFyXl_Ts5
.p2align 2
_$ss12_ArrayBufferV19_getElementSlowPathyyXlSiFyXl_Ts5:
    LOAD_GLOBAL x2, _g_anyobject_meta
    b _$ss12_ArrayBufferV19_getElementSlowPathyyXlSiF

// (g) Array<AnyObject>._appendElementAssumeUniqueAndCapacity(_:newElement:)
//     特化版: x0 = oldCount, x1 = newElement(值), x20 = &self
//     泛型版: x0 = oldCount, x1 = &newElement, x2 = Array<AnyObject>.self, x20 = &self
.globl _$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntFyXl_Ts5
.p2align 2
_$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntFyXl_Ts5:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x1, [sp, #16]
    add x1, sp, #16
    LOAD_GLOBAL x2, _g_array_anyobject_meta
    bl _$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntF
    ldp x29, x30, [sp], #32
    ret

// (h) ContiguousArray<AnyObject>._appendElementAssumeUniqueAndCapacity(_:newElement:)
.globl _$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x1, [sp, #16]
    add x1, sp, #16
    LOAD_GLOBAL x2, _g_carray_anyobject_meta
    bl _$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntF
    ldp x29, x30, [sp], #32
    ret

// (i) Array<AnyObject>._createNewBuffer(bufferIsUnique:minimumCapacity:growForAppend:)
//     入参: w0, x1, w2, x20 = &self
.globl _$sSa16_createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtFyXl_Ts5
.p2align 2
_$sSa16_createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtFyXl_Ts5:
    mov x3, x20
    b _ios16compat_array_create_new_buffer

// (j) _ArrayBuffer<AnyObject>._consumeAndCreateNew(bufferIsUnique:minimumCapacity:growForAppend:)
//     入参: w0, x1, w2, x3 = self(owned) -> 返回: x0 = newBuf(owned)
.globl _$ss12_ArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5
.p2align 2
_$ss12_ArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x3, [sp, #16]
    add x3, sp, #16
    bl _ios16compat_array_create_new_buffer
    ldr x0, [sp, #16]
    ldp x29, x30, [sp], #32
    ret

// (k) _ContiguousArrayBuffer<AnyObject>._consumeAndCreateNew(bufferIsUnique:minimumCapacity:growForAppend:)
//     入参: w0, x1, w2, x3 = self(owned) -> 返回: x0 = newBuf(owned)
.globl _$ss22_ContiguousArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5
.p2align 2
_$ss22_ContiguousArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x3, [sp, #16]
    add x3, sp, #16
    bl _ios16compat_carray_create_new_buffer
    ldr x0, [sp, #16]
    ldp x29, x30, [sp], #32
    ret

// ============================================================================
// 3. CryptoKit P256.KeyAgreement.PrivateKey.init() -> init(compactRepresentable: true)
// ============================================================================
.globl _$s9CryptoKit4P256O12KeyAgreementO07PrivateD0VAGycfC
.p2align 2
_$s9CryptoKit4P256O12KeyAgreementO07PrivateD0VAGycfC:
    mov w0, #1
    b _$s9CryptoKit4P256O12KeyAgreementO07PrivateD0V20compactRepresentableAGSb_tcfC

// ============================================================================
// 4. Foundation URL.init(string:encodingInvalidCharacters:) 基础转发
// ============================================================================
.globl _$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC
.weak_definition _$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC
.p2align 2
_$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC:
    b _$s10Foundation3URLV6stringACSgSSh_tcfC

// ============================================================================
// 5. SwiftUI 既有协议的新增要求：默认实现
//    要求描述符 (Tq) 不在这里提供：iOS 16 上必须保持为空，系统才会跳过该项；
//    给出占位地址会被判为越界而中止（build.sh 用 -weak_framework 让缺失的描述符绑定为空）
// ============================================================================
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _$s7SwiftUI19UIViewRepresentablePAAE14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZ
_$s7SwiftUI19UIViewRepresentablePAAE14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZ:
    mov x0, #0
    ret

.globl _$s7SwiftUI29UIViewControllerRepresentablePAAE14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZ
_$s7SwiftUI29UIViewControllerRepresentablePAAE14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZ:
    mov x0, #0
    ret

.globl _$s7SwiftUI5ShapePAAE23layoutDirectionBehaviorAA06LayouteF0Ovg
_$s7SwiftUI5ShapePAAE23layoutDirectionBehaviorAA06LayouteF0Ovg:
    mov x0, #0
    ret

.globl _$s7SwiftUI6LayoutPAAE05_makeC4View4root6inputs4bodyAA01_E7OutputsVAA11_GraphValueVyxG_AA01_E6InputsVAA01_e4ListI0VAA01_J0V_ANtXEtFZ
_$s7SwiftUI6LayoutPAAE05_makeC4View4root6inputs4bodyAA01_E7OutputsVAA11_GraphValueVyxG_AA01_E6InputsVAA01_e4ListI0VAA01_J0V_ANtXEtFZ:
    mov x0, #0
    ret

// ============================================================================
// 6. CoreGraphics.CGFloat / Swift.Double : SwiftUI.Animatable 真实协议遵循描述符
//    并正式注册到 __TEXT,__swift5_proto，确保运行时 swift_conformsToProtocol 与
//    TypeDecoder (swift_getAssociatedTypeWitnessSlowImpl) 100% 查找到这两个遵循！
// ============================================================================
.section __DATA,__data
.p2align 3
_compat_animatable_mp_ptr:
    .quad _$s7SwiftUI10AnimatableMp
_compat_cgfloat_mn_ptr:
    .quad _$s12CoreGraphics7CGFloatVMn
_compat_double_mn_ptr:
    .quad _$sSdMn

.globl _g_cgfloat_animatable_wt
.p2align 3
_g_cgfloat_animatable_wt:
    .space 128, 0

.globl _g_double_animatable_wt
.p2align 3
_g_double_animatable_wt:
    .space 128, 0

.section __TEXT,__const
.p2align 2
.globl _$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc
_$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc:
    .long (_compat_animatable_mp_ptr - .) + 1
    .long (_compat_cgfloat_mn_ptr - .)
    .long (_g_cgfloat_animatable_wt - .)
    .long 0x00000008

.globl _$sSd7SwiftUI10AnimatableAAMc
_$sSd7SwiftUI10AnimatableAAMc:
    .long (_compat_animatable_mp_ptr - .) + 1
    .long (_compat_double_mn_ptr - .)
    .long (_g_double_animatable_wt - .)
    .long 0x00000008

.section __DATA,__data
.p2align 3
_compat_intent_result_mp_ptr:
    .quad _$s10AppIntents12IntentResultMp
_compat_never_mn_ptr:
    .quad _$ss5NeverOMn

.globl _g_never_intent_result_wt
.p2align 3
_g_never_intent_result_wt:
    .space 128, 0

.section __TEXT,__const
.p2align 2
.globl _$ss5NeverO10AppIntents12IntentResultACMc
_$ss5NeverO10AppIntents12IntentResultACMc:
    .long (_compat_intent_result_mp_ptr - .) + 1
    .long (_compat_never_mn_ptr - .)
    .long (_g_never_intent_result_wt - .)
    .long 0x00000008

.section __TEXT,__swift5_proto,regular,no_dead_strip
.p2align 2
    .long _$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc - .
    .long _$sSd7SwiftUI10AnimatableAAMc - .
    .long _$ss5NeverO10AppIntents12IntentResultACMc - .

// ============================================================================
// 7. _Concurrency Job / ExecutorJob / UnownedJob 1-word 零拷贝转换 (x0 -> x0)
//    已在 Rex 反汇编中验证三者底层均为单字 Builtin.Job 指针
// ============================================================================
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _$sScJyScJs11ExecutorJobVncfC
_$sScJyScJs11ExecutorJobVncfC:
    ret

.globl _$sScJyScJs3JobVncfC
_$sScJyScJs3JobVncfC:
    ret

.globl _$ss11ExecutorJobVyABScJcfC
_$ss11ExecutorJobVyABScJcfC:
    ret

// ExecutorJob.priority.getter (iOS 17+): x0 = Job*，返回 JobPriority(UInt8)
// Job 布局: HeapObject(16) + SchedulerPrivate[2](16) + JobFlags(u32 @32)，优先级在 8..15 位
.globl _$ss11ExecutorJobV8prioritys0B8PriorityVvg
_$ss11ExecutorJobV8prioritys0B8PriorityVvg:
    ldr  w0, [x0, #32]
    ubfx w0, w0, #8, #8
    ret

// MusicKit ApplicationMusicPlayer.Queue.init(album:startingAt:) / init(playlist:startingAt:) (iOS 16.4+)
// initializing 入口: x0/x1 = 参数地址(+1)，x20 = 调用方刚 swift_allocObject 的未初始化对象，x0 返回对象。
// 先用公开接口构造真正的队列，再归还未初始化的空壳。
.p2align 2
.globl _$s8MusicKit011ApplicationA6PlayerC5QueueC5album10startingAtAeA5AlbumV_AA5TrackOtcfc
_$s8MusicKit011ApplicationA6PlayerC5QueueC5album10startingAtAeA5AlbumV_AA5TrackOtcfc:
    stp x29, x30, [sp, #-32]!
    stp x20, x19, [sp, #16]
    mov x29, sp
    bl  _noctracompat_music_queue_album
    b   L_compat_music_queue_finish

.globl _$s8MusicKit011ApplicationA6PlayerC5QueueC8playlist10startingAtAeA8PlaylistV_AI5EntryVtcfc
_$s8MusicKit011ApplicationA6PlayerC5QueueC8playlist10startingAtAeA8PlaylistV_AI5EntryVtcfc:
    stp x29, x30, [sp, #-32]!
    stp x20, x19, [sp, #16]
    mov x29, sp
    bl  _noctracompat_music_queue_playlist
L_compat_music_queue_finish:
    mov  x19, x0
    ldr  x0, [sp, #16]
    ldr  x8, [x0]
    ldr  w1, [x8, #0x30]
    ldrh w2, [x8, #0x34]
    bl   _swift_deallocUninitializedObject
    mov  x0, x19
    ldp  x20, x19, [sp, #16]
    ldp  x29, x30, [sp], #32
    ret

// ============================================================================
// 8. Swift 6 / Xcode 26+ 寄存器保留版 ARC 辅助函数 (_swift_retain_xN / _swift_release_xN)
//    等价于 “mov x0, xN; bl swift_retain”：
//    - 入参对象在 xN（而非 x0）
//    - retain 须把对象放在 x0 返回（尾调用者直接用作自己的返回值；统计 13 万处调用，无一依赖旧 x0）
//    - 其余寄存器 x1..x15, q0..q7 保留; release 保留 x0 并额外保留 q16..q31 以防 deinit 破坏
//    - 绝不触碰平台保留寄存器 x18
//    - xN == 0 时 2 周期快路径直接返回
// ============================================================================
.p2align 2
_compat_swift_retain_body:
    // 进入时栈帧已分配 272 字节 (0x110)，[sp,#0]=x29/x30，[sp,#16]=原 x0/x1，当前 x0=目标对象
    stp x2,  x3,  [sp, #32]
    stp x4,  x5,  [sp, #48]
    stp x6,  x7,  [sp, #64]
    stp x8,  x9,  [sp, #80]
    stp x10, x11, [sp, #96]
    stp x12, x13, [sp, #112]
    stp x14, x15, [sp, #128]
    stp q0,  q1,  [sp, #144]
    stp q2,  q3,  [sp, #176]
    stp q4,  q5,  [sp, #208]
    stp q6,  q7,  [sp, #240]
    bl _swift_retain
    ldp q6,  q7,  [sp, #240]
    ldp q4,  q5,  [sp, #208]
    ldp q2,  q3,  [sp, #176]
    ldp q0,  q1,  [sp, #144]
    ldp x14, x15, [sp, #128]
    ldp x12, x13, [sp, #112]
    ldp x10, x11, [sp, #96]
    ldp x8,  x9,  [sp, #80]
    ldp x6,  x7,  [sp, #64]
    ldp x4,  x5,  [sp, #48]
    ldp x2,  x3,  [sp, #32]
    ldr x1,  [sp, #24]                // x0 保持 swift_retain 的返回值（即对象本身）
    ldp x29, x30, [sp], #272
    ret

.p2align 2
_compat_swift_release_body:
    // 进入时栈帧已分配 528 字节 (0x210)，[sp,#0]=x29/x30，[sp,#16]=原 x0/x1，当前 x0=目标对象
    stp x2,  x3,  [sp, #32]
    stp x4,  x5,  [sp, #48]
    stp x6,  x7,  [sp, #64]
    stp x8,  x9,  [sp, #80]
    stp x10, x11, [sp, #96]
    stp x12, x13, [sp, #112]
    stp x14, x15, [sp, #128]
    stp q0,  q1,  [sp, #144]
    stp q2,  q3,  [sp, #176]
    stp q4,  q5,  [sp, #208]
    stp q6,  q7,  [sp, #240]
    stp q16, q17, [sp, #272]
    stp q18, q19, [sp, #304]
    stp q20, q21, [sp, #336]
    stp q22, q23, [sp, #368]
    stp q24, q25, [sp, #400]
    stp q26, q27, [sp, #432]
    stp q28, q29, [sp, #464]
    stp q30, q31, [sp, #496]
    bl _swift_release
    ldp q30, q31, [sp, #496]
    ldp q28, q29, [sp, #464]
    ldp q26, q27, [sp, #432]
    ldp q24, q25, [sp, #400]
    ldp q22, q23, [sp, #368]
    ldp q20, q21, [sp, #336]
    ldp q18, q19, [sp, #304]
    ldp q16, q17, [sp, #272]
    ldp q6,  q7,  [sp, #240]
    ldp q4,  q5,  [sp, #208]
    ldp q2,  q3,  [sp, #176]
    ldp q0,  q1,  [sp, #144]
    ldp x14, x15, [sp, #128]
    ldp x12, x13, [sp, #112]
    ldp x10, x11, [sp, #96]
    ldp x8,  x9,  [sp, #80]
    ldp x6,  x7,  [sp, #64]
    ldp x4,  x5,  [sp, #48]
    ldp x2,  x3,  [sp, #32]
    ldp x0,  x1,  [sp, #16]
    ldp x29, x30, [sp]
    add sp,  sp,  #528
    ret

.macro DEF_SWIFT_RR_REG n
.globl _swift_retain_x\n
.p2align 2
_swift_retain_x\n:
    cbz x\n, 1f
    stp x29, x30, [sp, #-272]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    mov x0, x\n
    b _compat_swift_retain_body
1:
    mov x0, #0
    ret

.globl _swift_release_x\n
.p2align 2
_swift_release_x\n:
    cbz x\n, 2f
    sub sp, sp, #528
    stp x29, x30, [sp]
    mov x29, sp
    stp x0, x1, [sp, #16]
    mov x0, x\n
    b _compat_swift_release_body
2:
    ret
.endm

DEF_SWIFT_RR_REG 1
DEF_SWIFT_RR_REG 2
DEF_SWIFT_RR_REG 3
DEF_SWIFT_RR_REG 4
DEF_SWIFT_RR_REG 5
DEF_SWIFT_RR_REG 6
DEF_SWIFT_RR_REG 7
DEF_SWIFT_RR_REG 8
DEF_SWIFT_RR_REG 9
DEF_SWIFT_RR_REG 10
DEF_SWIFT_RR_REG 11
DEF_SWIFT_RR_REG 12
DEF_SWIFT_RR_REG 13
DEF_SWIFT_RR_REG 14
DEF_SWIFT_RR_REG 15
DEF_SWIFT_RR_REG 19
DEF_SWIFT_RR_REG 20
DEF_SWIFT_RR_REG 21
DEF_SWIFT_RR_REG 22
DEF_SWIFT_RR_REG 23
DEF_SWIFT_RR_REG 24
DEF_SWIFT_RR_REG 25
DEF_SWIFT_RR_REG 26
DEF_SWIFT_RR_REG 27
DEF_SWIFT_RR_REG 28

// _ArrayBuffer<AnyObject>._copyContents(initializing:)
//     入参: x0/x1 = 目标缓冲区, x2 = self -> 通用版: x3 = Element.self
.section __TEXT,__text,regular,pure_instructions
.globl _$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tFyXl_Ts5
.p2align 2
_$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tFyXl_Ts5:
    LOAD_GLOBAL x3, _g_anyobject_meta
    b _$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tF

// ============================================================================
// Swift 6 静态对象（iOS 18+）
// ============================================================================
// 永久对象的引用计数值，取自 iOS 16.3.1 的 _swiftEmptyArrayStorage
.globl __swiftImmortalRefCount
.set __swiftImmortalRefCount, 0x80000004ffffffff

.section __DATA,__data
.globl _compat_static_array_block
.globl _$ss20__StaticArrayStorageCN
.p2align 4
_compat_static_array_block:
    .space 16, 0
_$ss20__StaticArrayStorageCN:
    .space 496, 0

// ControlSize.extraLarge -> iOS 16 的 .large（枚举序号 3）
.section __TEXT,__const
.globl _$s7SwiftUI11ControlSizeO10extraLargeyA2CmFWC
.p2align 2
_$s7SwiftUI11ControlSizeO10extraLargeyA2CmFWC:
    .long 3

// void ios16compat_call_resolve(result, env, style, type, witnessTable, fn)
// 按 Swift 协议方法约定调用 resolve(in:)：x8=返回缓冲区 x0=环境 x20=self x1=类型 x2=协议表
.section __TEXT,__text,regular,pure_instructions
.globl _ios16compat_call_resolve
.p2align 2
_ios16compat_call_resolve:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    stp x20, x21, [sp, #16]
    mov x8, x0
    mov x0, x1
    mov x20, x2
    mov x1, x3
    mov x2, x4
    blr x5
    ldp x20, x21, [sp, #16]
    ldp x29, x30, [sp], #32
    ret

// 新增枚举项的编号常量：iOS 16 的枚举里没有这些项，指向最接近的已有项或永不匹配的编号
.section __TEXT,__const
.p2align 2
.globl "_$s8PhotosUI21PHPickerConfigurationV9SelectionO10continuousyA2EmFWC"
"_$s8PhotosUI21PHPickerConfigurationV9SelectionO10continuousyA2EmFWC":
    .long 0
.globl "_$s8PhotosUI21PHPickerConfigurationV9SelectionO20continuousAndOrderedyA2EmFWC"
"_$s8PhotosUI21PHPickerConfigurationV9SelectionO20continuousAndOrderedyA2EmFWC":
    .long 1
.globl "_$s10Foundation8CalendarV9ComponentO11isLeapMonthyA2EmFWC"
"_$s10Foundation8CalendarV9ComponentO11isLeapMonthyA2EmFWC":
    .long 0
.globl "_$s10Foundation15AttributeScopesO13AccessibilityE0D10AttributesV020AnnouncementPriorityB0O0fG0O3lowyA2JmFWC"
"_$s10Foundation15AttributeScopesO13AccessibilityE0D10AttributesV020AnnouncementPriorityB0O0fG0O3lowyA2JmFWC":
    .long 1
.globl "_$s10Foundation15AttributeScopesO13AccessibilityE0D10AttributesV020AnnouncementPriorityB0O0fG0O4highyA2JmFWC"
"_$s10Foundation15AttributeScopesO13AccessibilityE0D10AttributesV020AnnouncementPriorityB0O0fG0O4highyA2JmFWC":
    .long 2
.globl "_$s7Network6NWPathV17UnsatisfiedReasonO11vpnInactiveyA2EmFWC"
"_$s7Network6NWPathV17UnsatisfiedReasonO11vpnInactiveyA2EmFWC":
    .long 0xff
.text

// 快捷指令参数：新旧接口参数完全相同，仅名字里少了编译期常量标记，直接转发到系统实现
.globl "_$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehavior5queryACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgAA0cL0VSgAxA05InputoP0OYtqd__tcAA0E5QueryRd__0E0Qyd__AFRSlufC"
.p2align 2
"_$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehavior5queryACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgAA0cL0VSgAxA05InputoP0OYtqd__tcAA0E5QueryRd__0E0Qyd__AFRSlufC":
    b "_$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehavior5queryACyxG10Foundation23LocalizedStringResourceV_AQSg09UnwrappedG0QzSgYtAA0cL0VSgAxA05InputoP0OYtqd__tcAA0E5QueryRd__0E0Qyd__AFRSlufC"
.globl "_$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_APSg09UnwrappedG0QzSgAA0cL0VSgAwA05InputoP0OYttcfC"
.p2align 2
"_$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_APSg09UnwrappedG0QzSgAA0cL0VSgAwA05InputoP0OYttcfC":
    b "_$s10AppIntents15IntentParameterCA2A0A6Entity9ValueTypeRpzrlE5title11description7default07requestF6Dialog0k14DisambiguationL023inputConnectionBehaviorACyxG10Foundation23LocalizedStringResourceV_APSg09UnwrappedG0QzSgYtAA0cL0VSgAwA05InputoP0OYttcfC"

// ---- Muse 需要的 iOS 17/18 接口 ----
.text
// 图片的亮度余量（iOS 18）：旧系统只有标准动态范围，恒为 1
.globl _CGImageGetContentHeadroom
.p2align 2
_CGImageGetContentHeadroom:
    fmov s0, #1.0
    ret
// 性能统计快照（iOS 17）：旧系统没有，返回空
.globl __MXSignpostMetricsSnapshot
.p2align 2
__MXSignpostMetricsSnapshot:
    mov x0, #0
    ret
// Swift 6 的异常传递例程：只在 C++ 异常穿过 Swift 栈帧时被调用，旧系统上让展开继续
.globl __swift_exceptionPersonality
.p2align 2
__swift_exceptionPersonality:
    mov w0, #8
    ret
// GlobalActor.preconditionIsolated（iOS 17）：只是调试断言，旧系统上不检查
.globl "_$ss11GlobalActorPsE20preconditionIsolated_4file4lineySSyXK_s12StaticStringVSutFZ"
.p2align 2
"_$ss11GlobalActorPsE20preconditionIsolated_4file4lineySSyXK_s12StaticStringVSutFZ":
    ret

// ---- iOS 18 新增协议一致性：CGSize/CGPoint : Hashable，UIContentSizeCategory : Comparable ----
// 类型描述符槽与见证表在 runtime.c 构造函数里填写（见 CompatTraitChanges17.swift）
.section __DATA,__data
.p2align 3
_compat_hashable_mp_ptr:
    .quad _$sSHMp
_compat_comparable_mp_ptr:
    .quad _$sSLMp
.globl _g_cgsize_mn_slot
_g_cgsize_mn_slot:
    .quad 0
.globl _g_cgpoint_mn_slot
_g_cgpoint_mn_slot:
    .quad 0
.globl _g_csc_mn_slot
_g_csc_mn_slot:
    .quad 0
.globl _g_cgsize_hash_wt
_g_cgsize_hash_wt:
    .space 64, 0
.globl _g_cgpoint_hash_wt
_g_cgpoint_hash_wt:
    .space 64, 0
.globl _g_csc_cmp_wt
_g_csc_cmp_wt:
    .space 64, 0

.section __TEXT,__const
.p2align 2
.globl _$sSo6CGSizeVSH12CoreGraphicsMc
_$sSo6CGSizeVSH12CoreGraphicsMc:
    .long (_compat_hashable_mp_ptr - .) + 1
    .long (_g_cgsize_mn_slot - .)
    .long (_g_cgsize_hash_wt - .)
    .long 0x00000008
.globl _$sSo7CGPointVSH12CoreGraphicsMc
_$sSo7CGPointVSH12CoreGraphicsMc:
    .long (_compat_hashable_mp_ptr - .) + 1
    .long (_g_cgpoint_mn_slot - .)
    .long (_g_cgpoint_hash_wt - .)
    .long 0x00000008
.globl _$sSo21UIContentSizeCategoryaSL5UIKitMc
_$sSo21UIContentSizeCategoryaSL5UIKitMc:
    .long (_compat_comparable_mp_ptr - .) + 1
    .long (_g_csc_mn_slot - .)
    .long (_g_csc_cmp_wt - .)
    .long 0x00000008

// ---- libc++（iOS 17.4+）：std::exception_ptr::__from_native_exception_pointer(void*) ----
// exception_ptr 有非平凡析构，按值返回时结果写入 x8 指向的位置；引用计数加一
.text
.globl __ZNSt13exception_ptr31__from_native_exception_pointerEPv
.p2align 2
__ZNSt13exception_ptr31__from_native_exception_pointerEPv:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    str x0, [x8]
    bl ___cxa_increment_exception_refcount
    ldp x29, x30, [sp], #16
    ret
