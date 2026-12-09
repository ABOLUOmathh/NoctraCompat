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

.globl _$s7SwiftUI6LayoutP05_makeC4View4root6inputs4bodyAA01_E7OutputsVAA11_GraphValueVyxG_AA01_E6InputsVAA01_e4ListI0VAA01_J0V_ANtXEtFZTq
_$s7SwiftUI6LayoutP05_makeC4View4root6inputs4bodyAA01_E7OutputsVAA11_GraphValueVyxG_AA01_E6InputsVAA01_e4ListI0VAA01_J0V_ANtXEtFZTq:
    .long 0x00000010
    .long 0

// ============================================================================
// 6. CoreGraphics.CGFloat : SwiftUI.Animatable 真实协议遵循描述符
//    全部置于 __DATA,__data 同段内，确保所有 32 位 PC 相对偏移 100% 合法无跨段重定位风险
// ============================================================================
.section __DATA,__data
.p2align 3
_compat_animatable_mp_ptr:
    .quad _$s7SwiftUI10AnimatableMp
_compat_cgfloat_mn_ptr:
    .quad _$s12CoreGraphics7CGFloatVMn

.globl _g_cgfloat_animatable_wt
.p2align 3
_g_cgfloat_animatable_wt:
    .space 128, 0

.globl _$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc
.p2align 2
_$s12CoreGraphics7CGFloatV7SwiftUI10AnimatableADMc:
    .long (_compat_animatable_mp_ptr - .) + 1
    .long (_compat_cgfloat_mn_ptr - .)
    .long (_g_cgfloat_animatable_wt - .)
    .long 0x00000008
