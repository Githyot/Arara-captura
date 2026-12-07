// Implementação do detector (ver DetectorMarcadores.h). Objective-C++ porque o OpenCV é C++.
#import <opencv2/opencv.hpp>
#import <opencv2/objdetect/aruco_detector.hpp>
#import "DetectorMarcadores.h"
#include <map>
#include <vector>

@implementation PoseClipe
@end

@implementation DetectorMarcadores {
    std::map<int, std::vector<cv::Point3d>> _cantos;   // id → 4 cantos em mm no referencial do clipe
    cv::aruco::ArucoDetector *_detector;
}

- (instancetype)initComCantos:(NSDictionary<NSNumber *, NSArray<NSNumber *> *> *)cantosMm {
    if ((self = [super init])) {
        for (NSNumber *chave in cantosMm) {
            NSArray<NSNumber *> *v = cantosMm[chave];   // 12 números: 4 cantos × (x, y, z)
            std::vector<cv::Point3d> cantos;
            for (int i = 0; i < 4; i++) cantos.emplace_back(v[3 * i].doubleValue, v[3 * i + 1].doubleValue, v[3 * i + 2].doubleValue);
            _cantos[chave.intValue] = cantos;
        }
        cv::aruco::DetectorParameters parametros;
        parametros.cornerRefinementMethod = cv::aruco::CORNER_REFINE_SUBPIX;   // canto com fração de pixel
        _detector = new cv::aruco::ArucoDetector(cv::aruco::getPredefinedDictionary(cv::aruco::DICT_4X4_50), parametros);
    }
    return self;
}

- (void)dealloc { delete _detector; }

static cv::Matx33d matrizK(simd_float3x3 k) {
    // simd é por coluna: columns[c][l]. OpenCV é por linha.
    return cv::Matx33d(k.columns[0][0], k.columns[1][0], k.columns[2][0],
                       k.columns[0][1], k.columns[1][1], k.columns[2][1],
                       k.columns[0][2], k.columns[1][2], k.columns[2][2]);
}

/// Ajusta um plano (normal n virada para a câmera, n·p = d) aos pontos de profundidade que caem dentro
/// do quadrilátero da placa na imagem de profundidade. Descarta furos (tinta preta pode não refletir o
/// infravermelho) e pontos longe do plano numa segunda passada. Devolve false se sobrar pouco ponto.
static bool planoDaPlaca(CVPixelBufferRef prof, const cv::Matx33d &Kp, const std::vector<cv::Point2f> &quad, cv::Vec3d &n, double &d) {
    CVPixelBufferLockBaseAddress(prof, kCVPixelBufferLock_ReadOnly);
    const int W = (int)CVPixelBufferGetWidth(prof), H = (int)CVPixelBufferGetHeight(prof);
    const size_t passo = CVPixelBufferGetBytesPerRow(prof);
    const uint8_t *base = (const uint8_t *)CVPixelBufferGetBaseAddress(prof);
    std::vector<cv::Point2f> contorno(quad.begin(), quad.end());
    cv::Rect caixa = cv::boundingRect(contorno) & cv::Rect(0, 0, W, H);
    std::vector<cv::Vec3d> pts;
    for (int y = caixa.y; y < caixa.y + caixa.height; y++) {
        const float *linha = (const float *)(base + y * passo);
        for (int x = caixa.x; x < caixa.x + caixa.width; x++) {
            float z = linha[x];
            if (!(z > 0.05f && z < 1.0f)) continue;                 // sem leitura ou fora do alcance
            if (cv::pointPolygonTest(contorno, cv::Point2f(x, y), false) < 0) continue;
            double zmm = z * 1000.0;                                 // metros → mm
            pts.emplace_back((x - Kp(0, 2)) * zmm / Kp(0, 0), (y - Kp(1, 2)) * zmm / Kp(1, 1), zmm);
        }
    }
    CVPixelBufferUnlockBaseAddress(prof, kCVPixelBufferLock_ReadOnly);
    for (int passada = 0; passada < 2; passada++) {
        if (pts.size() < 200) return false;
        cv::Mat M((int)pts.size(), 3, CV_64F, pts.data());
        cv::PCA pca(M, cv::Mat(), cv::PCA::DATA_AS_ROW);
        cv::Vec3d c(pca.mean.at<double>(0), pca.mean.at<double>(1), pca.mean.at<double>(2));
        n = cv::Vec3d(pca.eigenvectors.at<double>(2, 0), pca.eigenvectors.at<double>(2, 1), pca.eigenvectors.at<double>(2, 2));
        if (n[2] > 0) n = -n;                                        // normal virada para a câmera
        d = n.dot(c);
        if (passada == 0) {                                          // tira o que está a mais de 1,5 mm do plano
            std::vector<cv::Vec3d> bons;
            for (auto &p : pts) if (std::abs(n.dot(p) - d) < 1.5) bons.push_back(p);
            pts.swap(bons);
        }
    }
    return true;
}

- (nullable PoseClipe *)detectarEm:(CVPixelBufferRef)imagem intrinsecos:(simd_float3x3)intrinsecos
                       profundidade:(nullable CVPixelBufferRef)profundidade intrinsecosProfundidade:(simd_float3x3)intrinsecosProfundidade {
    // Plano Y (brilho) do quadro YUV do ARKit, sem copiar.
    CVPixelBufferLockBaseAddress(imagem, kCVPixelBufferLock_ReadOnly);
    cv::Mat cinza((int)CVPixelBufferGetHeightOfPlane(imagem, 0), (int)CVPixelBufferGetWidthOfPlane(imagem, 0), CV_8UC1,
                  CVPixelBufferGetBaseAddressOfPlane(imagem, 0), CVPixelBufferGetBytesPerRowOfPlane(imagem, 0));
    std::vector<std::vector<cv::Point2f>> cantos; std::vector<int> ids;
    _detector->detectMarkers(cinza, cantos, ids);
    CVPixelBufferUnlockBaseAddress(imagem, kCVPixelBufferLock_ReadOnly);

    std::vector<cv::Point3d> obj; std::vector<cv::Point2d> img;
    NSInteger achados = 0;
    for (size_t i = 0; i < ids.size(); i++) {
        auto it = _cantos.find(ids[i]);
        if (it == _cantos.end()) continue;                           // marcador que não é do clipe
        achados++;
        for (int k = 0; k < 4; k++) { obj.push_back(it->second[k]); img.emplace_back(cantos[i][k].x, cantos[i][k].y); }
    }
    if (achados == 0) return nil;

    const cv::Matx33d K = matrizK(intrinsecos);
    cv::Vec3d rvec, tvec;
    if (!cv::solvePnP(obj, img, K, cv::noArray(), rvec, tvec, false, cv::SOLVEPNP_SQPNP)) return nil;
    cv::solvePnPRefineLM(obj, img, K, cv::noArray(), rvec, tvec);
    cv::Matx33d R; cv::Rodrigues(rvec, R);

    // Erro de reprojeção: termômetro da qualidade do quadro (o app descarta quadros ruins).
    std::vector<cv::Point2d> proj; cv::projectPoints(obj, rvec, tvec, K, cv::noArray(), proj);
    double erro = 0; for (size_t i = 0; i < proj.size(); i++) erro += cv::norm(proj[i] - img[i]); erro /= proj.size();

    BOOL usouProf = NO;
    if (profundidade != NULL) {
        // Cantos de todos os marcadores do clipe projetados na imagem de profundidade: o contorno da placa.
        std::vector<cv::Point3d> todos; for (auto &par : _cantos) todos.insert(todos.end(), par.second.begin(), par.second.end());
        const cv::Matx33d Kp = matrizK(intrinsecosProfundidade);
        std::vector<cv::Point2d> pp; cv::projectPoints(todos, rvec, tvec, Kp, cv::noArray(), pp);
        std::vector<cv::Point2f> pf(pp.begin(), pp.end()), casco; cv::convexHull(pf, casco);
        cv::Vec3d n; double d;
        if (planoDaPlaca(profundidade, Kp, casco, n, d)) {
            // Fusão (a mesma de teste_rastreio.py): mantém a posição na imagem e o giro no plano da placa
            // vindos dos marcadores, troca a inclinação e a distância pelas da profundidade.
            cv::Vec3d c(0, 0, 0); for (auto &p : todos) c += cv::Vec3d(p.x, p.y, p.z); c *= 1.0 / todos.size();
            cv::Vec3d nPnp = R * cv::Vec3d(0, 1, 0); if (nPnp[2] > 0) nPnp = -nPnp;   // placa olha para +Y do clipe
            cv::Vec3d eixo = nPnp.cross(n);
            double ang = std::atan2(cv::norm(eixo), nPnp.dot(n));
            cv::Matx33d Rc = cv::Matx33d::eye();
            if (ang > 1e-9) cv::Rodrigues(eixo * (ang / cv::norm(eixo)), Rc);
            cv::Matx33d R2 = Rc * R;
            cv::Vec3d raio = R * c + tvec; raio *= 1.0 / cv::norm(raio);
            cv::Vec3d q = raio * (d / n.dot(raio));
            R = R2; tvec = q - R2 * c;
            usouProf = YES;
        }
    }

    PoseClipe *saida = [PoseClipe new];
    saida.rotacao = simd_matrix(simd_make_double3(R(0, 0), R(1, 0), R(2, 0)), simd_make_double3(R(0, 1), R(1, 1), R(2, 1)), simd_make_double3(R(0, 2), R(1, 2), R(2, 2)));
    saida.translacao = simd_make_double3(tvec[0], tvec[1], tvec[2]);
    saida.marcadores = achados; saida.erroReprojecaoPx = erro; saida.usouProfundidade = usouProf;
    return saida;
}
@end
