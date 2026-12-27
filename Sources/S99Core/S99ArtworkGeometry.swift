import CoreGraphics

/// Where every physical keycap sits in the keyboard artwork.
///
/// Coordinates are in artwork points (1981 × 742, origin top-left). The bundled bitmap is an exact
/// multiple of that size, so one scale factor maps them to the screen.
public struct S99KeycapGeometry: Equatable, Sendable {
    /// Hardware matrix index, same as `S99KeyDefinition.index`.
    public let index: Int
    /// The dished top of the keycap, where the legend is printed.
    public let face: CGRect
    /// The whole keycap including its sloped sides.
    public let base: CGRect
    /// Corner radius of the top edge of `face`; single-unit caps are almost square there.
    public let faceTopRadius: CGFloat
    public let faceBottomRadius: CGFloat

    /// Click target: the keycap plus its share of the gap to the neighbouring keys.
    public var hitRect: CGRect { base.insetBy(dx: -1.8, dy: -2.0) }
}

public enum S99ArtworkGeometry {
    public static let size = CGSize(width: 1981, height: 742)
    /// Corner radius of the case outline.
    public static let caseCornerRadius: CGFloat = 22
    public static let caseRect = CGRect(x: 4.6, y: 4.9, width: 1971.4, height: 732.1)
    /// Lenses of the lamps on the case.
    public static let capsLamp = CGRect(x: 26.3, y: 426.6, width: 8.3, height: 16)
    public static let numLamp = CGRect(x: 1585.7, y: 171, width: 16, height: 8.7)
    public static let lightBar = CGRect(x: 1521.5, y: 140.5, width: 10.5, height: 143.3)

    public static func keycap(_ index: Int) -> S99KeycapGeometry? { byIndex[index] }

    public static let byIndex: [Int: S99KeycapGeometry] =
        Dictionary(uniqueKeysWithValues: keycaps.map { ($0.index, $0) })

    public static let keycaps: [S99KeycapGeometry] = [
        cap(0, face: (63.9, 64.9, 128.5, 140.4), base: (50.5, 64.0, 141.5, 155.8), wide: false),
        cap(1, face: (186.1, 64.9, 250.7, 140.4), base: (172.7, 64.0, 263.7, 155.8), wide: false),
        cap(2, face: (283.6, 64.9, 348.2, 140.4), base: (270.2, 64.0, 361.2, 155.8), wide: false),
        cap(3, face: (381.0, 64.9, 445.6, 140.4), base: (367.6, 64.0, 458.6, 155.8), wide: false),
        cap(4, face: (478.5, 64.9, 543.1, 140.4), base: (465.1, 64.0, 556.1, 155.8), wide: false),
        cap(5, face: (599.2, 64.9, 663.8, 140.4), base: (585.8, 64.0, 676.8, 155.8), wide: false),
        cap(6, face: (696.7, 64.9, 761.3, 140.4), base: (683.3, 64.0, 774.3, 155.8), wide: false),
        cap(7, face: (794.1, 64.9, 858.7, 140.4), base: (780.7, 64.0, 871.7, 155.8), wide: false),
        cap(8, face: (891.6, 64.9, 956.2, 140.4), base: (878.2, 64.0, 969.2, 155.8), wide: false),
        cap(9, face: (1014.0, 64.9, 1078.6, 140.4), base: (1000.6, 64.0, 1091.6, 155.8), wide: false),
        cap(10, face: (1111.5, 64.9, 1176.1, 140.4), base: (1098.1, 64.0, 1189.1, 155.8), wide: false),
        cap(11, face: (1208.9, 64.9, 1273.5, 140.4), base: (1195.5, 64.0, 1286.5, 155.8), wide: false),
        cap(12, face: (1306.4, 64.9, 1371.0, 140.4), base: (1293.0, 64.0, 1384.0, 155.8), wide: false),
        cap(13, face: (1560.9, 64.9, 1625.5, 140.4), base: (1547.5, 64.0, 1638.5, 155.8), wide: false),
        cap(14, face: (1658.4, 64.9, 1723.0, 140.4), base: (1645.0, 64.0, 1736.0, 155.8), wide: false),
        cap(15, face: (1756.6, 64.9, 1821.2, 140.4), base: (1743.2, 64.0, 1834.2, 155.8), wide: false),
        cap(16, face: (63.9, 194.2, 128.5, 269.8), base: (50.5, 193.4, 141.5, 285.6), wide: false),
        cap(17, face: (161.4, 194.2, 226.0, 269.8), base: (148.0, 193.4, 239.0, 285.6), wide: false),
        cap(18, face: (258.8, 194.2, 323.4, 269.8), base: (245.4, 193.4, 336.4, 285.6), wide: false),
        cap(19, face: (356.3, 194.2, 420.9, 269.8), base: (342.9, 193.4, 433.9, 285.6), wide: false),
        cap(20, face: (453.7, 194.2, 518.3, 269.8), base: (440.3, 193.4, 531.3, 285.6), wide: false),
        cap(21, face: (551.2, 194.2, 615.8, 269.8), base: (537.8, 193.4, 628.8, 285.6), wide: false),
        cap(22, face: (648.7, 194.2, 713.3, 269.8), base: (635.3, 193.4, 726.3, 285.6), wide: false),
        cap(23, face: (746.1, 194.2, 810.7, 269.8), base: (732.7, 193.4, 823.7, 285.6), wide: false),
        cap(24, face: (843.6, 194.2, 908.2, 269.8), base: (830.2, 193.4, 921.2, 285.6), wide: false),
        cap(25, face: (941.0, 194.2, 1005.6, 269.8), base: (927.6, 193.4, 1018.6, 285.6), wide: false),
        cap(26, face: (1038.5, 194.2, 1103.1, 269.8), base: (1025.1, 193.4, 1116.1, 285.6), wide: false),
        cap(27, face: (1136.0, 194.2, 1200.6, 269.8), base: (1122.6, 193.4, 1213.6, 285.6), wide: false),
        cap(28, face: (1233.4, 194.2, 1298.0, 269.8), base: (1220.0, 193.4, 1311.0, 285.6), wide: false),
        cap(29, face: (1330.3, 194.2, 1489.6, 269.6), base: (1315.5, 193.4, 1503.3, 285.6), wide: true),
        cap(30, face: (1854.1, 64.9, 1918.7, 140.4), base: (1840.7, 64.0, 1931.7, 155.8), wide: false),
        cap(31, face: (1427.9, 64.9, 1492.5, 140.4), base: (1414.5, 64.0, 1505.5, 155.8), wide: false),
        cap(32, face: (66.8, 293.5, 177.9, 367.0), base: (51.0, 290.6, 192.0, 382.7), wide: true),
        cap(33, face: (209.8, 291.2, 274.4, 367.2), base: (196.4, 290.4, 287.4, 382.7), wide: false),
        cap(34, face: (307.3, 291.2, 371.9, 367.2), base: (293.9, 290.4, 384.9, 382.7), wide: false),
        cap(35, face: (404.7, 291.2, 469.3, 367.2), base: (391.3, 290.4, 482.3, 382.7), wide: false),
        cap(36, face: (502.2, 291.2, 566.8, 367.2), base: (488.8, 290.4, 579.8, 382.7), wide: false),
        cap(37, face: (599.6, 291.2, 664.2, 367.2), base: (586.2, 290.4, 677.2, 382.7), wide: false),
        cap(38, face: (697.1, 291.2, 761.7, 367.2), base: (683.7, 290.4, 774.7, 382.7), wide: false),
        cap(39, face: (794.6, 291.2, 859.2, 367.2), base: (781.2, 290.4, 872.2, 382.7), wide: false),
        cap(40, face: (892.0, 291.2, 956.6, 367.2), base: (878.6, 290.4, 969.6, 382.7), wide: false),
        cap(41, face: (989.5, 291.2, 1054.1, 367.2), base: (976.1, 290.4, 1067.1, 382.7), wide: false),
        cap(42, face: (1086.9, 291.2, 1151.5, 367.2), base: (1073.5, 290.4, 1164.5, 382.7), wide: false),
        cap(43, face: (1184.4, 291.2, 1249.0, 367.2), base: (1171.0, 290.4, 1262.0, 382.7), wide: false),
        cap(44, face: (1281.9, 291.2, 1346.5, 367.2), base: (1268.5, 290.4, 1359.5, 382.7), wide: false),
        cap(45, face: (1378.9, 293.6, 1490.1, 367.0), base: (1363.8, 290.6, 1503.6, 382.7), wide: true),
        cap(48, face: (66.7, 390.6, 202.2, 464.1), base: (51.0, 388.0, 216.5, 480.2), wide: true),
        cap(49, face: (234.4, 389.0, 299.0, 464.1), base: (221.0, 388.0, 312.0, 480.2), wide: false),
        cap(50, face: (331.9, 389.0, 396.5, 464.1), base: (318.5, 388.0, 409.5, 480.2), wide: false),
        cap(51, face: (429.3, 389.0, 493.9, 464.1), base: (415.9, 388.0, 506.9, 480.2), wide: false),
        cap(52, face: (526.8, 389.0, 591.4, 464.1), base: (513.4, 388.0, 604.4, 480.2), wide: false),
        cap(53, face: (624.2, 389.0, 688.8, 464.1), base: (610.8, 388.0, 701.8, 480.2), wide: false),
        cap(54, face: (721.7, 389.0, 786.3, 464.1), base: (708.3, 388.0, 799.3, 480.2), wide: false),
        cap(55, face: (819.2, 389.0, 883.8, 464.1), base: (805.8, 388.0, 896.8, 480.2), wide: false),
        cap(56, face: (916.6, 389.0, 981.2, 464.1), base: (903.2, 388.0, 994.2, 480.2), wide: false),
        cap(57, face: (1014.1, 389.0, 1078.7, 464.1), base: (1000.7, 388.0, 1091.7, 480.2), wide: false),
        cap(58, face: (1111.5, 389.0, 1176.1, 464.1), base: (1098.1, 388.0, 1189.1, 480.2), wide: false),
        cap(59, face: (1209.0, 389.0, 1273.6, 464.1), base: (1195.6, 388.0, 1286.6, 480.2), wide: false),
        cap(61, face: (1305.6, 390.6, 1490.1, 464.1), base: (1290.2, 388.0, 1503.6, 480.2), wide: true),
        cap(64, face: (66.7, 487.6, 250.1, 561.0), base: (51.0, 485.4, 264.6, 577.5), wide: true),
        cap(66, face: (282.9, 486.3, 347.5, 561.0), base: (269.5, 485.4, 360.5, 577.5), wide: false),
        cap(67, face: (380.4, 486.3, 445.0, 561.0), base: (367.0, 485.4, 458.0, 577.5), wide: false),
        cap(68, face: (477.8, 486.3, 542.4, 561.0), base: (464.4, 485.4, 555.4, 577.5), wide: false),
        cap(69, face: (575.3, 486.3, 639.9, 561.0), base: (561.9, 485.4, 652.9, 577.5), wide: false),
        cap(70, face: (672.7, 486.3, 737.3, 561.0), base: (659.3, 485.4, 750.3, 577.5), wide: false),
        cap(71, face: (770.2, 486.3, 834.8, 561.0), base: (756.8, 485.4, 847.8, 577.5), wide: false),
        cap(72, face: (867.7, 486.3, 932.3, 561.0), base: (854.3, 485.4, 945.3, 577.5), wide: false),
        cap(73, face: (965.1, 486.3, 1029.7, 561.0), base: (951.7, 485.4, 1042.7, 577.5), wide: false),
        cap(74, face: (1062.6, 486.3, 1127.2, 561.0), base: (1049.2, 485.4, 1140.2, 577.5), wide: false),
        cap(75, face: (1160.0, 486.3, 1224.6, 561.0), base: (1146.6, 485.4, 1237.6, 577.5), wide: false),
        cap(77, face: (1257.6, 488.0, 1392.5, 560.2), base: (1242.0, 485.4, 1407.0, 577.5), wide: true),
        cap(78, face: (1445.8, 505.8, 1510.4, 579.8), base: (1432.4, 504.5, 1523.4, 597.0), wide: false),
        cap(79, face: (1560.9, 486.3, 1625.5, 561.0), base: (1547.5, 485.4, 1638.5, 577.5), wide: false),
        cap(80, face: (66.8, 586.0, 153.0, 656.7), base: (51.0, 583.2, 167.0, 672.8), wide: true),
        cap(81, face: (187.9, 586.0, 274.9, 656.7), base: (173.0, 583.2, 289.2, 672.8), wide: true),
        cap(82, face: (310.0, 586.0, 396.5, 656.7), base: (295.0, 583.2, 411.2, 672.8), wide: true),
        cap(85, face: (431.0, 585.6, 1003.4, 656.7), base: (417.0, 583.2, 1016.0, 672.8), wide: true),
        cap(89, face: (1037.0, 585.4, 1101.6, 658.2), base: (1023.6, 583.4, 1114.6, 672.8), wide: false),
        cap(90, face: (1135.4, 585.4, 1200.0, 658.2), base: (1122.0, 583.4, 1213.0, 672.8), wide: false),
        cap(92, face: (1232.4, 585.4, 1297.0, 658.2), base: (1219.0, 583.4, 1310.0, 672.8), wide: false),
        cap(93, face: (1348.4, 602.4, 1413.0, 676.8), base: (1335.0, 601.0, 1426.0, 692.0), wide: false),
        cap(94, face: (1445.9, 602.4, 1510.5, 676.8), base: (1432.5, 601.0, 1523.5, 692.0), wide: false),
        cap(95, face: (1543.4, 602.4, 1608.0, 676.8), base: (1530.0, 601.0, 1621.0, 692.0), wide: false),
        cap(96, face: (1560.9, 194.2, 1625.5, 269.8), base: (1547.5, 193.4, 1638.5, 285.6), wide: false),
        cap(97, face: (1658.4, 194.2, 1723.0, 269.8), base: (1645.0, 193.4, 1736.0, 285.6), wide: false),
        cap(98, face: (1756.6, 194.2, 1821.2, 269.8), base: (1743.2, 193.4, 1834.2, 285.6), wide: false),
        cap(99, face: (1854.1, 194.2, 1918.7, 269.8), base: (1840.7, 193.4, 1931.7, 285.6), wide: false),
        cap(100, face: (1560.9, 291.2, 1625.5, 367.2), base: (1547.5, 290.4, 1638.5, 382.7), wide: false),
        cap(101, face: (1658.4, 291.2, 1723.0, 367.2), base: (1645.0, 290.4, 1736.0, 382.7), wide: false),
        cap(102, face: (1756.6, 291.2, 1821.2, 367.2), base: (1743.2, 290.4, 1834.2, 382.7), wide: false),
        cap(103, face: (1560.9, 389.0, 1625.5, 464.1), base: (1547.5, 388.0, 1638.5, 480.2), wide: false),
        cap(104, face: (1658.4, 389.0, 1723.0, 464.1), base: (1645.0, 388.0, 1736.0, 480.2), wide: false),
        cap(105, face: (1756.6, 389.0, 1821.2, 464.1), base: (1743.2, 388.0, 1834.2, 480.2), wide: false),
        cap(106, face: (1854.1, 293.0, 1918.6, 464.1), base: (1840.6, 290.6, 1931.8, 480.2), wide: true),
        cap(107, face: (1658.4, 486.3, 1723.0, 561.0), base: (1645.0, 485.4, 1736.0, 577.5), wide: false),
        cap(108, face: (1756.6, 486.3, 1821.2, 561.0), base: (1743.2, 485.4, 1834.2, 577.5), wide: false),
        cap(109, face: (1658.4, 585.4, 1723.0, 658.2), base: (1645.0, 583.4, 1736.0, 672.8), wide: false),
        cap(110, face: (1756.6, 585.4, 1821.2, 658.2), base: (1743.2, 583.4, 1834.2, 672.8), wide: false),
        cap(111, face: (1854.1, 486.6, 1918.8, 658.6), base: (1840.6, 485.4, 1931.8, 672.8), wide: true),
    ]

    private static func cap(
        _ index: Int,
        face f: (CGFloat, CGFloat, CGFloat, CGFloat),
        base b: (CGFloat, CGFloat, CGFloat, CGFloat),
        wide: Bool
    ) -> S99KeycapGeometry {
        S99KeycapGeometry(
            index: index,
            face: CGRect(x: f.0, y: f.1, width: f.2 - f.0, height: f.3 - f.1),
            base: CGRect(x: b.0, y: b.1, width: b.2 - b.0, height: b.3 - b.1),
            faceTopRadius: wide ? 7.0 : 3.2,
            faceBottomRadius: wide ? 7.5 : 8.5
        )
    }
}
