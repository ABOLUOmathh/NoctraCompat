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
TAIL_FWD _swift_getTypeByMangledNameInContext2, _swift_getTypeByMangledNameInContext
TAIL_FWD _swift_getTypeByMangledNameInContextInMetadataState2, _swift_getTypeByMangledNameInContextInMetadataState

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
// 5. SwiftUI 协议新增 Resilient 方法描述符 (Tq) 占位
// ============================================================================
.section __TEXT,__const
.p2align 2
.globl _$s7SwiftUI19UIViewRepresentableP14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZTq
_$s7SwiftUI19UIViewRepresentableP14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZTq:
    .long 0x00000010
    .long 0

.globl _$s7SwiftUI29UIViewControllerRepresentableP14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZTq
_$s7SwiftUI29UIViewControllerRepresentableP14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZTq:
    .long 0x00000010
    .long 0

.globl _$s7SwiftUI5ShapeP23layoutDirectionBehaviorAA06LayouteF0OvgTq
_$s7SwiftUI5ShapeP23layoutDirectionBehaviorAA06LayouteF0OvgTq:
    .long 0x00000032
    .long 0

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

// 供 scripts/retarget_conformances.py 把工具栏遵循改指到系统类型
.globl _compat_optional_mn_ptr
_compat_optional_mn_ptr:
    .quad _$sSqMn
.globl _compat_conditional_mn_ptr
_compat_conditional_mn_ptr:
    .quad _$s7SwiftUI19_ConditionalContentVMn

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

.section __TEXT,__swift5_proto,regular,no_dead_strip
.p2align 2
    .long _$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc - .
    .long _$sSd7SwiftUI10AnimatableAAMc - .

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

// ============================================================================
// 8. Swift 6 / Xcode 26+ 寄存器保留版 ARC 辅助函数 (_swift_retain_xN / _swift_release_xN)
//    已在 Rex 尾调用 (initializeWithCopy) 反汇编中验证：
//    - 入参对象在 xN（而非 x0）
//    - 必须完整保留 x0（及调用者活跃寄存器 x0..x15, q0..q7; release 额外保留 q16..q31 以防 deinit 破坏）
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
    ldp x0,  x1,  [sp, #16]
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

// ============================================================================
// 9. Swift 5.6+ _swift_isUniquelyReferenced* -> iOS 15 原生 NonObjC 变体
// ============================================================================
TAIL_FWD _swift_isUniquelyReferenced, _swift_isUniquelyReferencedNonObjC
TAIL_FWD _swift_isUniquelyReferenced_nonNull, _swift_isUniquelyReferencedNonObjC_nonNull
TAIL_FWD _swift_isUniquelyReferenced_nonNull_bridgeObject, _swift_isUniquelyReferencedNonObjC_nonNull_bridgeObject

// ============================================================================
// 10. iOS 16+ ObjC 寄存器保留版 ARC (_objc_retain_xN / _objc_release_xN)
//     转发至 iOS 15 原生 _objc_retain / _objc_release：
//     - _objc_retain_xN 必须通过 x0 返回 retain 后的对象指针（xN == 0 时返回 x0 = 0），
//       并完整保留其余调用者寄存器 (x1..x15, q0..q7)
//     - _objc_release_xN 返回 void，完整保留 x0..x15, q0..q7, q16..q31
// ============================================================================
.p2align 2
_compat_objc_retain_body:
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
    bl _objc_retain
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
    ldr x1,  [sp, #24]
    ldp x29, x30, [sp], #272
    ret

.p2align 2
_compat_objc_release_body:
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
    bl _objc_release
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

.macro DEF_OBJC_RR_REG n
.globl _objc_retain_x\n
.p2align 2
_objc_retain_x\n:
    cbz x\n, 1f
    stp x29, x30, [sp, #-272]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    mov x0, x\n
    b _compat_objc_retain_body
1:
    mov x0, #0
    ret

.globl _objc_release_x\n
.p2align 2
_objc_release_x\n:
    cbz x\n, 2f
    sub sp, sp, #528
    stp x29, x30, [sp]
    mov x29, sp
    stp x0, x1, [sp, #16]
    mov x0, x\n
    b _compat_objc_release_body
2:
    ret
.endm

DEF_OBJC_RR_REG 1
DEF_OBJC_RR_REG 2
DEF_OBJC_RR_REG 3
DEF_OBJC_RR_REG 4
DEF_OBJC_RR_REG 5
DEF_OBJC_RR_REG 6
DEF_OBJC_RR_REG 7
DEF_OBJC_RR_REG 8
DEF_OBJC_RR_REG 9
DEF_OBJC_RR_REG 10
DEF_OBJC_RR_REG 11
DEF_OBJC_RR_REG 12
DEF_OBJC_RR_REG 13
DEF_OBJC_RR_REG 14
DEF_OBJC_RR_REG 15
DEF_OBJC_RR_REG 19
DEF_OBJC_RR_REG 20
DEF_OBJC_RR_REG 21
DEF_OBJC_RR_REG 22
DEF_OBJC_RR_REG 23
DEF_OBJC_RR_REG 24
DEF_OBJC_RR_REG 25
DEF_OBJC_RR_REG 26
DEF_OBJC_RR_REG 27
DEF_OBJC_RR_REG 28

.section __TEXT,__text,regular,pure_instructions
.p2align 2

// ============================================================================
// iOS 15.0-15.2 Swift 5.5 Concurrency 取消防重入保护层
// ============================================================================
.globl _compat_cancellation_handler_thunk
.p2align 2
_compat_cancellation_handler_thunk:
    cbz     x20, L_compat_cancel_thunk_ret
    stp     x19, x21, [sp, #-48]!
    stp     x20, xzr, [sp, #16]
    stp     x29, x30, [sp, #32]
    add     x29, sp, #32
    ldp     x19, x21, [x20]
    bl      _compat_concurrency_handler_enter
    cbz     x19, L_compat_cancel_thunk_exit
    mov     x20, x21
    blr     x19
L_compat_cancel_thunk_exit:
    bl      _compat_concurrency_handler_exit
    ldp     x29, x30, [sp, #32]
    ldr     x20, [sp, #16]
    ldp     x19, x21, [sp], #48
L_compat_cancel_thunk_ret:
    ret

TAIL_FWD _$sScT6cancelyyF, _compat_concurrency_Task_cancel
TAIL_FWD _$sScG9cancelAllyyF, _compat_concurrency_TaskGroup_cancelAll
TAIL_FWD _$sScg9cancelAllyyF, _compat_concurrency_ThrowingTaskGroup_cancelAll
TAIL_FWD _swift_taskGroup_destroy, _compat_concurrency_taskGroup_destroy
TAIL_FWD _swift_task_addCancellationHandler, _compat_concurrency_addCancellationHandler
TAIL_FWD _swift_task_removeCancellationHandler, _compat_concurrency_removeCancellationHandler

.section __TEXT,__text,regular,pure_instructions
.p2align 2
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
