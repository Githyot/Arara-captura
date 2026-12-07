// Detector dos marcadores ArUco do clipe: acha os marcadores no quadro da câmera e calcula a pose do
// clipe (solvePnP), com a opção de corrigir a inclinação e a distância pela profundidade do Face ID.
// O mesmo cálculo foi testado em Python com câmera sintética (registro-movimento/clipe/teste_rastreio.py).
#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

/// Resultado de um quadro. Pose no referencial da câmera do OpenCV (x direita, y para baixo, z para a
/// frente), em mm: ponto do clipe p vai para rotacao * p + translacao.
@interface PoseClipe : NSObject
@property (nonatomic) simd_double3x3 rotacao;
@property (nonatomic) simd_double3 translacao;
@property (nonatomic) NSInteger marcadores;        // quantos marcadores do clipe foram achados
@property (nonatomic) double erroReprojecaoPx;     // erro médio dos cantos depois do ajuste
@property (nonatomic) BOOL usouProfundidade;       // true quando o plano da placa veio do Face ID
@end

@interface DetectorMarcadores : NSObject

/// cantosMm: para cada id de marcador, os 4 cantos (x,y,z em mm no referencial do clipe), na ordem do
/// OpenCV (sup-esq, sup-dir, inf-dir, inf-esq como a câmera vê). Vem do clipe_marcadores.json.
- (instancetype)initComCantos:(NSDictionary<NSNumber *, NSArray<NSNumber *> *> *)cantosMm;

/// Acha o clipe na imagem (plano Y do quadro do ARKit, em tons de cinza) e devolve a pose, ou nil.
/// intrinsecos: matriz K da câmera para esta imagem (do ARCamera.intrinsics).
/// profundidade: mapa de profundidade em metros (Float32) do Face ID, ou NULL quando o quadro não tem;
/// intrinsecosProfundidade: K já reduzida para o tamanho do mapa de profundidade.
- (nullable PoseClipe *)detectarEm:(CVPixelBufferRef)imagem
                        intrinsecos:(simd_float3x3)intrinsecos
                        profundidade:(nullable CVPixelBufferRef)profundidade
             intrinsecosProfundidade:(simd_float3x3)intrinsecosProfundidade;
@end

NS_ASSUME_NONNULL_END
