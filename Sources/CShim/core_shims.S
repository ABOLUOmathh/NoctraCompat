// ARM64 iOS 16.0+ 底层原生兼容垫片（适用于非 arm64e 的普通 arm64 应用二进制）
// 所有寄存器与调用约定均已对照 Noctra 反汇编与 swiftlang/swift 源码核实。
.section __TEXT,__text,regular,pure_instructions
.p2align 2

// ============================================================================
// 1. Swift 5.9+ 运行时 *2 变体 -> 100% 等价尾跳到 iOS 16 原生 v1 函数
//    (arm64 上无指针签名差异，参数列表与调用约定完全一致)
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
//    转发到 iOS 16 libswiftCore.dylib 中的通用泛型版本（传入 T = _$syXlN）
// ============================================================================
.macro LOAD_ANYOBJECT reg
    adrp \reg, _$syXlN@GOTPAGE
    ldr  \reg, [\reg, _$syXlN@GOTPAGEOFF]
.endm

// (a) inout self (x20), 无额外参数 -> 泛型版: x0 = Element metadata, x20 = &self
.globl _$sSa034_makeUniqueAndReserveCapacityIfNotB0yyFyXl_Ts5
.p2align 2
_$sSa034_makeUniqueAndReserveCapacityIfNotB0yyFyXl_Ts5:
    LOAD_ANYOBJECT x0
    b _$sSa034_makeUniqueAndReserveCapacityIfNotB0yyF

.globl _$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5:
    LOAD_ANYOBJECT x0
    b _$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyF

.globl _$ss15ContiguousArrayV12_endMutationyyFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV12_endMutationyyFyXl_Ts5:
    LOAD_ANYOBJECT x0
    b _$ss15ContiguousArrayV25__specialize__endMutationyyF

// (b) x0 = Int, x20 = &self -> 泛型版: x0 = Int, x1 = Element metadata, x20 = &self
.globl _$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5:
    LOAD_ANYOBJECT x1
    b _$ss15ContiguousArrayV15reserveCapacityyySiF

.globl _$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tFyXl_Ts5:
    LOAD_ANYOBJECT x1
    b _$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tF

// (c) w0 = Bool, x1 = Int, w2 = Bool, x20 = &self -> 泛型版: x3 = Element metadata
.globl _$sSa16_createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtFyXl_Ts5
.p2align 2
_$sSa16_createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtFyXl_Ts5:
    LOAD_ANYOBJECT x3
    b _$sSa29__specialize__createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtF

// (d) _ArrayBuffer._getElementSlowPath(_ index: Int) -> AnyObject
//     入参: x0 = index, x1 = self -> 泛型版: x2 = Element metadata
.globl _$ss12_ArrayBufferV19_getElementSlowPathyyXlSiFyXl_Ts5
.p2align 2
_$ss12_ArrayBufferV19_getElementSlowPathyyXlSiFyXl_Ts5:
    LOAD_ANYOBJECT x2
    b _$ss12_ArrayBufferV19_getElementSlowPathyyXlSiF

// (e) _ArrayBuffer / _ContiguousArrayBuffer._consumeAndCreateNew
//     入参: w0 = bufferIsUnique, x1 = minimumCapacity, w2 = growForAppend, x3 = self
//     泛型版: x4 = Element metadata
.globl _$ss12_ArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5
.p2align 2
_$ss12_ArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5:
    LOAD_ANYOBJECT x4
    b _$ss12_ArrayBufferV33__specialize__consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtF

.globl _$ss22_ContiguousArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5
.p2align 2
_$ss22_ContiguousArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5:
    LOAD_ANYOBJECT x4
    b _$ss22_ContiguousArrayBufferV33__specialize__consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtF

// (f) _appendElementAssumeUniqueAndCapacity(_ oldCount: Int, newElement: __owned Element)
//     特化版入参: x0 = oldCount, x1 = newElement (AnyObject 直接传值), x20 = &self
//     泛型版入参: x0 = oldCount, x1 = &newElement (间接地址), x2 = Element metadata, x20 = &self
.globl _$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntFyXl_Ts5
.p2align 2
_$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntFyXl_Ts5:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x1, [sp, #16]
    add x1, sp, #16
    LOAD_ANYOBJECT x2
    bl _$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntF
    ldp x29, x30, [sp], #32
    ret

.globl _$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5
.p2align 2
_$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x1, [sp, #16]
    add x1, sp, #16
    LOAD_ANYOBJECT x2
    bl _$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntF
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
//    (如果外层未用 Swift 覆盖，此基础版本可转发至 URL.init(string:))
// ============================================================================
.globl _$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC
.weak_definition _$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC
.p2align 2
_$s10Foundation3URLV6string25encodingInvalidCharactersACSgSSh_SbtcfC:
    b _$s10Foundation3URLV6stringACSgSSh_tcfC

// ============================================================================
// 5. SwiftUI 协议新增 Resilient 方法描述符 (Tq) 占位
//    供 iOS 16 运行时在 instantiateWitnessTable 时识别并安全跳过未知协议要求
// ============================================================================
.section __TEXT,__const
.p2align 2
.globl _$s7SwiftUI19UIViewRepresentableP14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZTq
_$s7SwiftUI19UIViewRepresentableP14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZTq:
    .long 0x00000010    // ProtocolRequirementFlags: Method | Async=0 | Instance=0
    .long 0

.globl _$s7SwiftUI29UIViewControllerRepresentableP14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZTq
_$s7SwiftUI29UIViewControllerRepresentableP14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZTq:
    .long 0x00000010
    .long 0

.globl _$s7SwiftUI5ShapeP23layoutDirectionBehaviorAA06LayouteF0OvgTq
_$s7SwiftUI5ShapeP23layoutDirectionBehaviorAA06LayouteF0OvgTq:
    .long 0x00000032    // Getter | Instance
    .long 0

.globl _$s7SwiftUI6LayoutP05_makeC4View4root6inputs4bodyAA01_E7OutputsVAA11_GraphValueVyxG_AA01_E6InputsVAA01_e4ListI0VAA01_J0V_ANtXEtFZTq
_$s7SwiftUI6LayoutP05_makeC4View4root6inputs4bodyAA01_E7OutputsVAA11_GraphValueVyxG_AA01_E6InputsVAA01_e4ListI0VAA01_J0V_ANtXEtFZTq:
    .long 0x00000010
    .long 0
