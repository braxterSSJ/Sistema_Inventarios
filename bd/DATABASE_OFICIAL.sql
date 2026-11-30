-- phpMyAdmin SQL Dump
-- version 5.2.1
-- https://www.phpmyadmin.net/
--
-- Servidor: 127.0.0.1:3308
-- Tiempo de generación: 07-10-2026 a las 12:05:41
-- Versión del servidor: 10.4.32-MariaDB
-- Versión de PHP: 8.2.12

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Base de datos: `sistema_inventarios`
--

DELIMITER $$
--
-- Procedimientos
--
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_agregar_detalle_compra` (IN `p_id_compra` INT, IN `p_id_producto` INT, IN `p_cantidad` INT, IN `p_precio_unitario` DECIMAL(12,2))   BEGIN
    INSERT INTO detalle_compra
    (
        id_compra,
        id_producto,
        cantidad,
        precio_unitario
    )
    VALUES
    (
        p_id_compra,
        p_id_producto,
        p_cantidad,
        p_precio_unitario
    );

    UPDATE compra
    SET
        subtotal = (
            SELECT COALESCE(SUM(subtotal), 0)
            FROM detalle_compra
            WHERE id_compra = p_id_compra
        ),
        impuesto = ROUND(
            (
                SELECT COALESCE(SUM(subtotal), 0)
                FROM detalle_compra
                WHERE id_compra = p_id_compra
            ) * 0.18,
            2
        ),
        total = ROUND(
            (
                SELECT COALESCE(SUM(subtotal), 0)
                FROM detalle_compra
                WHERE id_compra = p_id_compra
            ) * 1.18,
            2
        )
    WHERE id_compra = p_id_compra;

    SELECT
        id_compra,
        subtotal,
        impuesto,
        total
    FROM compra
    WHERE id_compra = p_id_compra;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_agregar_detalle_venta` (IN `p_id_venta` INT, IN `p_id_producto` INT, IN `p_cantidad` INT, IN `p_precio_unitario` DECIMAL(12,2), IN `p_descuento` DECIMAL(12,2))   BEGIN
    INSERT INTO detalle_venta
    (
        id_venta,
        id_producto,
        cantidad,
        precio_unitario,
        descuento
    )
    VALUES
    (
        p_id_venta,
        p_id_producto,
        p_cantidad,
        p_precio_unitario,
        p_descuento
    );

    UPDATE venta
    SET
        subtotal = (
            SELECT COALESCE(SUM(subtotal), 0)
            FROM detalle_venta
            WHERE id_venta = p_id_venta
        ),
        impuesto = ROUND(
            (
                SELECT COALESCE(SUM(subtotal), 0)
                FROM detalle_venta
                WHERE id_venta = p_id_venta
            ) * 0.18,
            2
        ),
        total = ROUND(
            (
                SELECT COALESCE(SUM(subtotal), 0)
                FROM detalle_venta
                WHERE id_venta = p_id_venta
            ) * 1.18,
            2
        )
    WHERE id_venta = p_id_venta;

    SELECT
        id_venta,
        subtotal,
        impuesto,
        total
    FROM venta
    WHERE id_venta = p_id_venta;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_generar_alertas` ()   BEGIN

    -- Se eliminan solamente las alertas pendientes para
    -- reconstruir el estado actual del inventario.
    DELETE FROM alerta
    WHERE estado = 'PENDIENTE';

    -- ========================================================
    -- 1. STOCK CRITICO
    -- ========================================================

    INSERT INTO alerta
    (
        id_producto,
        tipo_alerta,
        mensaje,
        nivel
    )
    SELECT
        id_producto,
        'STOCK_CRITICO',
        CONCAT(
            'El producto ', nombre,
            ' tiene stock critico de ', stock,
            ' unidades. Stock minimo: ', stock_minimo, '.'
        ),
        'CRITICO'
    FROM producto
    WHERE estado = 1
      AND stock <= FLOOR(stock_minimo / 2);

    -- ========================================================
    -- 2. STOCK BAJO
    -- ========================================================

    INSERT INTO alerta
    (
        id_producto,
        tipo_alerta,
        mensaje,
        nivel
    )
    SELECT
        id_producto,
        'STOCK_BAJO',
        CONCAT(
            'El producto ', nombre,
            ' tiene stock bajo de ', stock,
            ' unidades. Stock minimo: ', stock_minimo, '.'
        ),
        'ADVERTENCIA'
    FROM producto
    WHERE estado = 1
      AND stock > FLOOR(stock_minimo / 2)
      AND stock <= stock_minimo;

    -- ========================================================
    -- 3. SOBRESTOCK
    -- ========================================================

    INSERT INTO alerta
    (
        id_producto,
        tipo_alerta,
        mensaje,
        nivel
    )
    SELECT
        id_producto,
        'SOBRESTOCK',
        CONCAT(
            'El producto ', nombre,
            ' tiene ', stock,
            ' unidades y supera el stock maximo de ',
            stock_maximo, '.'
        ),
        'INFO'
    FROM producto
    WHERE estado = 1
      AND stock > stock_maximo;

    -- ========================================================
    -- 4. PROXIMO AGOTAMIENTO
    -- ========================================================

    INSERT INTO alerta
    (
        id_producto,
        tipo_alerta,
        mensaje,
        nivel
    )
    SELECT
        p.id_producto,
        'PROXIMO_AGOTAMIENTO',
        CONCAT(
            'El producto ', p.nombre,
            ' podria agotarse en aproximadamente ',
            ROUND(
                p.stock / NULLIF(vh.ventas_historicas / 30, 0),
                1
            ),
            ' dias.'
        ),
        'ADVERTENCIA'
    FROM producto p

    INNER JOIN
    (
        SELECT
            dv.id_producto,
            SUM(dv.cantidad) AS ventas_historicas
        FROM detalle_venta dv
        INNER JOIN venta v
            ON v.id_venta = dv.id_venta
        WHERE v.fecha_venta >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
          AND v.fecha_venta <= NOW()
          AND v.estado = 'REGISTRADA'
        GROUP BY dv.id_producto
    ) vh
        ON vh.id_producto = p.id_producto

    WHERE p.estado = 1
      AND vh.ventas_historicas > 0
      AND (
          p.stock / NULLIF(vh.ventas_historicas / 30, 0)
      ) <= 7
      AND p.stock > FLOOR(p.stock_minimo / 2)
      AND p.stock <= p.stock_maximo;

END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_generar_predicciones` ()   BEGIN

    DELETE FROM prediccion;

    INSERT INTO prediccion
    (
        id_producto,
        periodo,
        ventas_historicas,
        promedio_diario,
        demanda_estimada,
        stock_actual,
        dias_cobertura,
        recomendacion
    )
    SELECT
        p.id_producto,
        DATE_FORMAT(CURDATE(), '%Y-%m') AS periodo,
        COALESCE(vh.ventas_historicas, 0) AS ventas_historicas,

        ROUND(
            COALESCE(vh.ventas_historicas, 0) / 30,
            2
        ) AS promedio_diario,

        ROUND(
            COALESCE(vh.ventas_historicas, 0),
            2
        ) AS demanda_estimada,

        p.stock AS stock_actual,

        CASE
            WHEN COALESCE(vh.ventas_historicas, 0) = 0
                THEN NULL
            ELSE ROUND(
                p.stock / (vh.ventas_historicas / 30),
                2
            )
        END AS dias_cobertura,

        CASE
            WHEN COALESCE(vh.ventas_historicas, 0) = 0
                THEN 'Sin historial suficiente para predecir demanda.'

            WHEN p.stock <= FLOOR(p.stock_minimo / 2)
                THEN 'Stock critico. Se recomienda realizar una compra urgente.'

            WHEN p.stock <= p.stock_minimo
                THEN 'Stock bajo. Se recomienda realizar una compra.'

            WHEN p.stock > p.stock_maximo
                THEN 'Existe riesgo de sobrestock.'

            WHEN p.stock /
                 NULLIF(vh.ventas_historicas / 30, 0) <= 7
                THEN 'El producto podria agotarse pronto.'

            ELSE
                'Nivel de inventario adecuado.'
        END AS recomendacion

    FROM producto p

    LEFT JOIN
    (
        SELECT
            dv.id_producto,
            SUM(dv.cantidad) AS ventas_historicas
        FROM detalle_venta dv
        INNER JOIN venta v
            ON v.id_venta = dv.id_venta
        WHERE v.fecha_venta >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
          AND v.fecha_venta <= NOW()
          AND v.estado = 'REGISTRADA'
        GROUP BY dv.id_producto
    ) vh
        ON vh.id_producto = p.id_producto

    WHERE p.estado = 1;

END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_registrar_compra` (IN `p_numero_compra` VARCHAR(30), IN `p_id_proveedor` INT, IN `p_id_usuario` INT)   BEGIN
    INSERT INTO compra
    (
        numero_compra,
        id_proveedor,
        id_usuario,
        subtotal,
        impuesto,
        total
    )
    VALUES
    (
        p_numero_compra,
        p_id_proveedor,
        p_id_usuario,
        0.00,
        0.00,
        0.00
    );

    SELECT LAST_INSERT_ID() AS id_compra;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_registrar_venta` (IN `p_numero_venta` VARCHAR(30), IN `p_id_cliente` INT, IN `p_id_usuario` INT, IN `p_metodo_pago` VARCHAR(20))   BEGIN
    INSERT INTO venta
    (
        numero_venta,
        id_cliente,
        id_usuario,
        metodo_pago
    )
    VALUES
    (
        p_numero_venta,
        p_id_cliente,
        p_id_usuario,
        p_metodo_pago
    );

    SELECT LAST_INSERT_ID() AS id_venta;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `alerta`
--

CREATE TABLE `alerta` (
  `id_alerta` int(11) NOT NULL,
  `id_producto` int(11) NOT NULL,
  `tipo_alerta` enum('STOCK_CRITICO','STOCK_BAJO','SOBRESTOCK','PROXIMO_AGOTAMIENTO') NOT NULL,
  `mensaje` varchar(255) NOT NULL,
  `nivel` enum('INFO','ADVERTENCIA','CRITICO') NOT NULL DEFAULT 'ADVERTENCIA',
  `estado` enum('PENDIENTE','ATENDIDA') NOT NULL DEFAULT 'PENDIENTE',
  `fecha_alerta` datetime NOT NULL DEFAULT current_timestamp(),
  `fecha_atencion` datetime DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `alerta`
--

INSERT INTO `alerta` (`id_alerta`, `id_producto`, `tipo_alerta`, `mensaje`, `nivel`, `estado`, `fecha_alerta`, `fecha_atencion`) VALUES
(1, 1, 'SOBRESTOCK', 'El producto Arroz Costeño 5KG tiene 112 unidades y supera el stock maximo de 100.', 'INFO', 'PENDIENTE', '2026-10-07 05:00:51', NULL);

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `categoria`
--

CREATE TABLE `categoria` (
  `id_categoria` int(11) NOT NULL,
  `nombre` varchar(80) NOT NULL,
  `descripcion` varchar(200) DEFAULT NULL,
  `estado` tinyint(1) NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `categoria`
--

INSERT INTO `categoria` (`id_categoria`, `nombre`, `descripcion`, `estado`) VALUES
(1, 'ABARROTES', 'Productos de primera necesidad', 1),
(2, 'BEBIDAS', 'Bebidas y refrescos', 1),
(3, 'LIMPIEZA', 'Productos de limpieza', 1),
(4, 'HIGIENE PERSONAL', 'Productos de higiene personal', 1),
(5, 'LACTEOS', 'Productos lácteos', 1);

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `cliente`
--

CREATE TABLE `cliente` (
  `id_cliente` int(11) NOT NULL,
  `documento` varchar(20) NOT NULL,
  `nombre_completo` varchar(120) NOT NULL,
  `telefono` varchar(20) DEFAULT NULL,
  `correo` varchar(100) DEFAULT NULL,
  `direccion` varchar(200) DEFAULT NULL,
  `estado` tinyint(1) NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `cliente`
--

INSERT INTO `cliente` (`id_cliente`, `documento`, `nombre_completo`, `telefono`, `correo`, `direccion`, `estado`) VALUES
(1, '00000001', 'Cliente General', '999000000', 'cliente@correo.com', 'Lima', 1),
(2, '12345678', 'Juan Perez', '999111111', 'juan@gmail.com', 'Lima', 1),
(3, '87654321', 'Maria Garcia', '999222222', 'maria@gmail.com', 'Lima', 1);

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `compra`
--

CREATE TABLE `compra` (
  `id_compra` int(11) NOT NULL,
  `numero_compra` varchar(30) NOT NULL,
  `fecha_compra` datetime NOT NULL DEFAULT current_timestamp(),
  `id_proveedor` int(11) NOT NULL,
  `id_usuario` int(11) NOT NULL,
  `subtotal` decimal(12,2) NOT NULL DEFAULT 0.00,
  `impuesto` decimal(12,2) NOT NULL DEFAULT 0.00,
  `total` decimal(12,2) NOT NULL DEFAULT 0.00,
  `estado` enum('REGISTRADA','ANULADA') NOT NULL DEFAULT 'REGISTRADA'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `compra`
--

INSERT INTO `compra` (`id_compra`, `numero_compra`, `fecha_compra`, `id_proveedor`, `id_usuario`, `subtotal`, `impuesto`, `total`, `estado`) VALUES
(1, 'C-1791359038498', '2026-10-07 02:44:09', 2, 1, 40.00, 7.20, 47.20, 'REGISTRADA'),
(2, 'COMP-PRUEBA-001', '2026-10-07 02:46:44', 2, 1, 40.00, 7.20, 47.20, 'REGISTRADA'),
(3, 'C-1791367232189', '2026-10-07 05:00:34', 2, 1, 456.00, 82.08, 538.08, 'REGISTRADA');

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `detalle_compra`
--

CREATE TABLE `detalle_compra` (
  `id_detalle_compra` int(11) NOT NULL,
  `id_compra` int(11) NOT NULL,
  `id_producto` int(11) NOT NULL,
  `cantidad` int(11) NOT NULL,
  `precio_unitario` decimal(12,2) NOT NULL,
  `subtotal` decimal(12,2) GENERATED ALWAYS AS (`cantidad` * `precio_unitario`) STORED
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `detalle_compra`
--

INSERT INTO `detalle_compra` (`id_detalle_compra`, `id_compra`, `id_producto`, `cantidad`, `precio_unitario`) VALUES
(1, 1, 1, 5, 8.00),
(2, 2, 1, 5, 8.00),
(3, 3, 1, 57, 8.00);

--
-- Disparadores `detalle_compra`
--
DELIMITER $$
CREATE TRIGGER `trg_detalle_compra_after_insert` AFTER INSERT ON `detalle_compra` FOR EACH ROW BEGIN
    DECLARE v_stock_anterior INT;
    DECLARE v_stock_nuevo INT;
    DECLARE v_usuario INT;
    DECLARE v_referencia VARCHAR(50);

    SELECT stock
    INTO v_stock_anterior
    FROM producto
    WHERE id_producto = NEW.id_producto
    FOR UPDATE;

    SELECT id_usuario, numero_compra
    INTO v_usuario, v_referencia
    FROM compra
    WHERE id_compra = NEW.id_compra;

    SET v_stock_nuevo = v_stock_anterior + NEW.cantidad;

    UPDATE producto
    SET stock = v_stock_nuevo
    WHERE id_producto = NEW.id_producto;

    INSERT INTO movimiento_inventario
    (
        id_producto,
        tipo_movimiento,
        origen,
        referencia,
        cantidad,
        stock_anterior,
        stock_nuevo,
        observacion,
        id_usuario
    )
    VALUES
    (
        NEW.id_producto,
        'ENTRADA',
        'COMPRA',
        v_referencia,
        NEW.cantidad,
        v_stock_anterior,
        v_stock_nuevo,
        'Entrada de mercaderia por compra',
        v_usuario
    );
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `trg_detalle_compra_before_insert` BEFORE INSERT ON `detalle_compra` FOR EACH ROW BEGIN
    IF NEW.cantidad <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La cantidad de compra debe ser mayor que cero.';
    END IF;

    IF NEW.precio_unitario < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El precio unitario de compra no puede ser negativo.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM producto
        WHERE id_producto = NEW.id_producto
          AND estado = 1
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El producto no existe o esta inactivo.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM compra
        WHERE id_compra = NEW.id_compra
          AND estado = 'REGISTRADA'
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La compra no existe o no esta registrada.';
    END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `detalle_venta`
--

CREATE TABLE `detalle_venta` (
  `id_detalle_venta` int(11) NOT NULL,
  `id_venta` int(11) NOT NULL,
  `id_producto` int(11) NOT NULL,
  `cantidad` int(11) NOT NULL,
  `precio_unitario` decimal(12,2) NOT NULL,
  `descuento` decimal(12,2) NOT NULL DEFAULT 0.00,
  `subtotal` decimal(12,2) GENERATED ALWAYS AS (`cantidad` * `precio_unitario` - `descuento`) STORED
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `detalle_venta`
--

INSERT INTO `detalle_venta` (`id_detalle_venta`, `id_venta`, `id_producto`, `cantidad`, `precio_unitario`, `descuento`) VALUES
(1, 1, 3, 1, 4.50, 0.00),
(2, 2, 1, 5, 8.00, 0.00);

--
-- Disparadores `detalle_venta`
--
DELIMITER $$
CREATE TRIGGER `trg_detalle_venta_after_insert` AFTER INSERT ON `detalle_venta` FOR EACH ROW BEGIN
    DECLARE v_stock_anterior INT;
    DECLARE v_stock_nuevo INT;
    DECLARE v_usuario INT;
    DECLARE v_referencia VARCHAR(50);

    SELECT stock
    INTO v_stock_anterior
    FROM producto
    WHERE id_producto = NEW.id_producto
    FOR UPDATE;

    SELECT id_usuario, numero_venta
    INTO v_usuario, v_referencia
    FROM venta
    WHERE id_venta = NEW.id_venta;

    SET v_stock_nuevo = v_stock_anterior - NEW.cantidad;

    UPDATE producto
    SET stock = v_stock_nuevo
    WHERE id_producto = NEW.id_producto;

    INSERT INTO movimiento_inventario
    (
        id_producto,
        tipo_movimiento,
        origen,
        referencia,
        cantidad,
        stock_anterior,
        stock_nuevo,
        observacion,
        id_usuario
    )
    VALUES
    (
        NEW.id_producto,
        'SALIDA',
        'VENTA',
        v_referencia,
        NEW.cantidad,
        v_stock_anterior,
        v_stock_nuevo,
        'Salida de mercaderia por venta',
        v_usuario
    );
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `trg_detalle_venta_before_insert` BEFORE INSERT ON `detalle_venta` FOR EACH ROW BEGIN
    DECLARE v_stock INT;

    IF NEW.cantidad <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La cantidad de venta debe ser mayor que cero.';
    END IF;

    IF NEW.precio_unitario < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El precio unitario de venta no puede ser negativo.';
    END IF;

    IF NEW.descuento < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El descuento no puede ser negativo.';
    END IF;

    IF NEW.descuento > (NEW.cantidad * NEW.precio_unitario) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El descuento no puede superar el subtotal del detalle.';
    END IF;

    SELECT stock
    INTO v_stock
    FROM producto
    WHERE id_producto = NEW.id_producto
      AND estado = 1
    FOR UPDATE;

    IF v_stock IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El producto no existe o esta inactivo.';
    END IF;

    IF v_stock < NEW.cantidad THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Stock insuficiente para realizar la venta.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM venta
        WHERE id_venta = NEW.id_venta
          AND estado = 'REGISTRADA'
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'La venta no existe o no esta registrada.';
    END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `movimiento_inventario`
--

CREATE TABLE `movimiento_inventario` (
  `id_movimiento` int(11) NOT NULL,
  `id_producto` int(11) NOT NULL,
  `tipo_movimiento` enum('ENTRADA','SALIDA','AJUSTE') NOT NULL,
  `origen` enum('COMPRA','VENTA','MANUAL','SISTEMA') NOT NULL,
  `referencia` varchar(50) DEFAULT NULL,
  `cantidad` int(11) NOT NULL,
  `stock_anterior` int(11) NOT NULL,
  `stock_nuevo` int(11) NOT NULL,
  `observacion` varchar(255) DEFAULT NULL,
  `id_usuario` int(11) DEFAULT NULL,
  `fecha_movimiento` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `movimiento_inventario`
--

INSERT INTO `movimiento_inventario` (`id_movimiento`, `id_producto`, `tipo_movimiento`, `origen`, `referencia`, `cantidad`, `stock_anterior`, `stock_nuevo`, `observacion`, `id_usuario`, `fecha_movimiento`) VALUES
(1, 1, 'ENTRADA', 'COMPRA', 'C-1791359038498', 5, 50, 55, 'Entrada de mercaderia por compra', 1, '2026-10-07 02:44:09'),
(2, 1, 'ENTRADA', 'COMPRA', 'COMP-PRUEBA-001', 5, 55, 60, 'Entrada de mercaderia por compra', 1, '2026-10-07 02:46:44'),
(3, 3, 'SALIDA', 'VENTA', 'VENT-PRUEBA-001', 1, 45, 44, 'Salida de mercaderia por venta', 1, '2026-10-07 02:55:32'),
(4, 1, 'SALIDA', 'VENTA', 'V-1791361860107', 5, 60, 55, 'Salida de mercaderia por venta', 1, '2026-10-07 03:31:01'),
(5, 1, 'ENTRADA', 'COMPRA', 'C-1791367232189', 57, 55, 112, 'Entrada de mercaderia por compra', 1, '2026-10-07 05:00:34');

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `prediccion`
--

CREATE TABLE `prediccion` (
  `id_prediccion` int(11) NOT NULL,
  `id_producto` int(11) NOT NULL,
  `periodo` varchar(20) NOT NULL,
  `ventas_historicas` int(11) NOT NULL DEFAULT 0,
  `promedio_diario` decimal(12,2) NOT NULL DEFAULT 0.00,
  `demanda_estimada` decimal(12,2) NOT NULL DEFAULT 0.00,
  `stock_actual` int(11) NOT NULL DEFAULT 0,
  `dias_cobertura` decimal(12,2) DEFAULT NULL,
  `recomendacion` varchar(255) DEFAULT NULL,
  `fecha_prediccion` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `prediccion`
--

INSERT INTO `prediccion` (`id_prediccion`, `id_producto`, `periodo`, `ventas_historicas`, `promedio_diario`, `demanda_estimada`, `stock_actual`, `dias_cobertura`, `recomendacion`, `fecha_prediccion`) VALUES
(31, 1, '2026-10', 5, 0.17, 5.00, 55, 330.00, 'Nivel de inventario adecuado.', '2026-10-07 04:58:26'),
(32, 2, '2026-10', 0, 0.00, 0.00, 30, NULL, 'Sin historial suficiente para predecir demanda.', '2026-10-07 04:58:26'),
(33, 3, '2026-10', 1, 0.03, 1.00, 44, 1320.00, 'Nivel de inventario adecuado.', '2026-10-07 04:58:26'),
(34, 4, '2026-10', 0, 0.00, 0.00, 25, NULL, 'Sin historial suficiente para predecir demanda.', '2026-10-07 04:58:26'),
(35, 5, '2026-10', 0, 0.00, 0.00, 40, NULL, 'Sin historial suficiente para predecir demanda.', '2026-10-07 04:58:26'),
(36, 6, '2026-10', 0, 0.00, 0.00, 20, NULL, 'Sin historial suficiente para predecir demanda.', '2026-10-07 04:58:26'),
(37, 7, '2026-10', 0, 0.00, 0.00, 35, NULL, 'Sin historial suficiente para predecir demanda.', '2026-10-07 04:58:26'),
(38, 8, '2026-10', 0, 0.00, 0.00, 60, NULL, 'Sin historial suficiente para predecir demanda.', '2026-10-07 04:58:26');

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `producto`
--

CREATE TABLE `producto` (
  `id_producto` int(11) NOT NULL,
  `codigo` varchar(30) NOT NULL,
  `nombre` varchar(120) NOT NULL,
  `descripcion` varchar(255) DEFAULT NULL,
  `id_categoria` int(11) NOT NULL,
  `id_proveedor` int(11) NOT NULL,
  `unidad_medida` varchar(30) NOT NULL DEFAULT 'UNIDAD',
  `precio_compra` decimal(12,2) NOT NULL DEFAULT 0.00,
  `precio_venta` decimal(12,2) NOT NULL DEFAULT 0.00,
  `stock` int(11) NOT NULL DEFAULT 0,
  `stock_minimo` int(11) NOT NULL DEFAULT 5,
  `stock_maximo` int(11) NOT NULL DEFAULT 100,
  `estado` tinyint(1) NOT NULL DEFAULT 1,
  `fecha_registro` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `producto`
--

INSERT INTO `producto` (`id_producto`, `codigo`, `nombre`, `descripcion`, `id_categoria`, `id_proveedor`, `unidad_medida`, `precio_compra`, `precio_venta`, `stock`, `stock_minimo`, `stock_maximo`, `estado`, `fecha_registro`) VALUES
(1, 'P001', 'Arroz Costeño 5KG', '', 1, 1, 'UNIDAD', 8.00, 22.50, 112, 10, 100, 1, '2026-10-07 07:10:59'),
(2, 'P002', 'Aceite Primor 1L', 'Aceite vegetal 1 litro', 1, 1, 'UNIDAD', 8.00, 10.50, 30, 8, 80, 1, '2026-10-07 07:10:59'),
(3, 'P003', 'Azucar Rubia 1KG', 'Azucar rubia 1 kilogramo', 1, 2, 'UNIDAD', 3.20, 4.50, 44, 10, 100, 1, '2026-10-07 07:10:59'),
(4, 'P004', 'Gaseosa Inca Kola 1.5L', 'Gaseosa sabor tradicional', 2, 3, 'UNIDAD', 5.00, 7.00, 25, 8, 60, 1, '2026-10-07 07:10:59'),
(5, 'P005', 'Leche Gloria 400g', 'Leche evaporada', 5, 2, 'UNIDAD', 3.50, 4.80, 40, 10, 80, 1, '2026-10-07 07:10:59'),
(6, 'P006', 'Detergente Ariel 1KG', 'Detergente para ropa', 3, 1, 'UNIDAD', 9.50, 12.50, 20, 5, 50, 1, '2026-10-07 07:10:59'),
(7, 'P007', 'Jabon Dove 90g', 'Jabon de tocador', 4, 2, 'UNIDAD', 3.00, 4.50, 35, 8, 70, 1, '2026-10-07 07:10:59'),
(8, 'P008', 'Agua San Luis 625ml', 'Agua mineral sin gas', 2, 3, 'UNIDAD', 1.50, 2.50, 60, 15, 120, 1, '2026-10-07 07:10:59');

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `proveedor`
--

CREATE TABLE `proveedor` (
  `id_proveedor` int(11) NOT NULL,
  `ruc` varchar(11) DEFAULT NULL,
  `razon_social` varchar(120) NOT NULL,
  `contacto` varchar(100) DEFAULT NULL,
  `telefono` varchar(20) DEFAULT NULL,
  `correo` varchar(100) DEFAULT NULL,
  `direccion` varchar(200) DEFAULT NULL,
  `estado` tinyint(1) NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `proveedor`
--

INSERT INTO `proveedor` (`id_proveedor`, `ruc`, `razon_social`, `contacto`, `telefono`, `correo`, `direccion`, `estado`) VALUES
(1, '20100000001', 'Distribuidora Peruana S.A.C.', 'Carlos Perez', '999111222', 'ventas@distribuidora.com', 'Lima', 1),
(2, '20200000002', 'Comercial Los Andes S.A.C.', 'Maria Lopez', '999333444', 'contacto@andes.com', 'Lima', 1),
(3, '20300000003', 'Productos del Pacifico S.A.C.', 'Luis Torres', '999555666', 'ventas@pacifico.com', 'Callao', 1);

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `rol`
--

CREATE TABLE `rol` (
  `id_rol` int(11) NOT NULL,
  `nombre` varchar(50) NOT NULL,
  `descripcion` varchar(150) DEFAULT NULL,
  `estado` tinyint(1) NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `rol`
--

INSERT INTO `rol` (`id_rol`, `nombre`, `descripcion`, `estado`) VALUES
(1, 'ADMINISTRADOR', 'Acceso completo al sistema', 1),
(2, 'VENDEDOR', 'Registro y consulta de ventas', 1),
(3, 'ALMACENERO', 'Gestión y control de inventario', 1);

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `usuario`
--

CREATE TABLE `usuario` (
  `id_usuario` int(11) NOT NULL,
  `usuario` varchar(50) NOT NULL,
  `password` varchar(255) NOT NULL,
  `nombre_completo` varchar(120) NOT NULL,
  `correo` varchar(100) DEFAULT NULL,
  `id_rol` int(11) NOT NULL,
  `estado` tinyint(1) NOT NULL DEFAULT 1,
  `fecha_registro` datetime NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `usuario`
--

INSERT INTO `usuario` (`id_usuario`, `usuario`, `password`, `nombre_completo`, `correo`, `id_rol`, `estado`, `fecha_registro`) VALUES
(1, 'admin', 'admin123', 'Administrador del Sistema', 'admin@sistema.com', 1, 1, '2026-10-07 07:10:59'),
(2, 'vendedor', '123456', 'Usuario Vendedor', 'vendedor@sistema.com', 2, 1, '2026-10-07 07:10:59'),
(3, 'almacen', '123456', 'Usuario Almacenero', 'almacen@sistema.com', 3, 1, '2026-10-07 07:10:59'),
(5, 'almacen_prueba', '1234', 'Usuario Almacén', 'almacen@gmail.com', 3, 1, '2026-10-07 03:16:33');

-- --------------------------------------------------------

--
-- Estructura de tabla para la tabla `venta`
--

CREATE TABLE `venta` (
  `id_venta` int(11) NOT NULL,
  `numero_venta` varchar(30) NOT NULL,
  `fecha_venta` datetime NOT NULL DEFAULT current_timestamp(),
  `id_cliente` int(11) DEFAULT NULL,
  `id_usuario` int(11) NOT NULL,
  `subtotal` decimal(12,2) NOT NULL DEFAULT 0.00,
  `impuesto` decimal(12,2) NOT NULL DEFAULT 0.00,
  `total` decimal(12,2) NOT NULL DEFAULT 0.00,
  `metodo_pago` enum('EFECTIVO','TARJETA','YAPE','PLIN','TRANSFERENCIA') NOT NULL DEFAULT 'EFECTIVO',
  `estado` enum('REGISTRADA','ANULADA') NOT NULL DEFAULT 'REGISTRADA'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

--
-- Volcado de datos para la tabla `venta`
--

INSERT INTO `venta` (`id_venta`, `numero_venta`, `fecha_venta`, `id_cliente`, `id_usuario`, `subtotal`, `impuesto`, `total`, `metodo_pago`, `estado`) VALUES
(1, 'VENT-PRUEBA-001', '2026-10-07 02:55:32', 2, 1, 4.50, 0.81, 5.31, 'TARJETA', 'REGISTRADA'),
(2, 'V-1791361860107', '2026-10-07 03:31:01', 1, 1, 40.00, 7.20, 47.20, 'EFECTIVO', 'REGISTRADA');

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_compras_resumen`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_compras_resumen` (
`id_compra` int(11)
,`numero_compra` varchar(30)
,`fecha_compra` datetime
,`proveedor` varchar(120)
,`usuario` varchar(120)
,`subtotal` decimal(12,2)
,`impuesto` decimal(12,2)
,`total` decimal(12,2)
,`estado` enum('REGISTRADA','ANULADA')
);

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_dashboard_productos_vendidos`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_dashboard_productos_vendidos` (
`id_producto` int(11)
,`codigo` varchar(30)
,`producto` varchar(120)
,`unidades_vendidas` decimal(32,0)
,`importe_vendido` decimal(34,2)
);

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_dashboard_stock`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_dashboard_stock` (
`total_productos` bigint(21)
,`unidades_stock` decimal(32,0)
,`valor_inventario` decimal(44,2)
,`productos_criticos` decimal(22,0)
,`productos_stock_bajo` decimal(22,0)
,`productos_sobrestock` decimal(22,0)
);

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_dashboard_ventas_mes`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_dashboard_ventas_mes` (
`periodo` varchar(7)
,`cantidad_ventas` bigint(21)
,`subtotal` decimal(34,2)
,`impuesto` decimal(34,2)
,`total` decimal(34,2)
);

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_inventario`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_inventario` (
`id_producto` int(11)
,`codigo` varchar(30)
,`producto` varchar(120)
,`categoria` varchar(80)
,`proveedor` varchar(120)
,`precio_compra` decimal(12,2)
,`precio_venta` decimal(12,2)
,`stock` int(11)
,`stock_minimo` int(11)
,`stock_maximo` int(11)
,`estado_stock` varchar(10)
,`valor_inventario` decimal(22,2)
);

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_kardex`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_kardex` (
`id_movimiento` int(11)
,`fecha_movimiento` datetime
,`codigo` varchar(30)
,`producto` varchar(120)
,`tipo_movimiento` enum('ENTRADA','SALIDA','AJUSTE')
,`origen` enum('COMPRA','VENTA','MANUAL','SISTEMA')
,`referencia` varchar(50)
,`cantidad` int(11)
,`stock_anterior` int(11)
,`stock_nuevo` int(11)
,`observacion` varchar(255)
,`usuario` varchar(120)
);

-- --------------------------------------------------------

--
-- Estructura Stand-in para la vista `vw_ventas_resumen`
-- (Véase abajo para la vista actual)
--
CREATE TABLE `vw_ventas_resumen` (
`id_venta` int(11)
,`numero_venta` varchar(30)
,`fecha_venta` datetime
,`cliente` varchar(120)
,`vendedor` varchar(120)
,`metodo_pago` enum('EFECTIVO','TARJETA','YAPE','PLIN','TRANSFERENCIA')
,`subtotal` decimal(12,2)
,`impuesto` decimal(12,2)
,`total` decimal(12,2)
,`estado` enum('REGISTRADA','ANULADA')
);

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_compras_resumen`
--
DROP TABLE IF EXISTS `vw_compras_resumen`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_compras_resumen`  AS SELECT `c`.`id_compra` AS `id_compra`, `c`.`numero_compra` AS `numero_compra`, `c`.`fecha_compra` AS `fecha_compra`, `p`.`razon_social` AS `proveedor`, `u`.`nombre_completo` AS `usuario`, `c`.`subtotal` AS `subtotal`, `c`.`impuesto` AS `impuesto`, `c`.`total` AS `total`, `c`.`estado` AS `estado` FROM ((`compra` `c` join `proveedor` `p` on(`c`.`id_proveedor` = `p`.`id_proveedor`)) join `usuario` `u` on(`c`.`id_usuario` = `u`.`id_usuario`)) ;

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_dashboard_productos_vendidos`
--
DROP TABLE IF EXISTS `vw_dashboard_productos_vendidos`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_dashboard_productos_vendidos`  AS SELECT `p`.`id_producto` AS `id_producto`, `p`.`codigo` AS `codigo`, `p`.`nombre` AS `producto`, coalesce(sum(`dv`.`cantidad`),0) AS `unidades_vendidas`, coalesce(sum(`dv`.`subtotal`),0) AS `importe_vendido` FROM ((`producto` `p` left join `detalle_venta` `dv` on(`p`.`id_producto` = `dv`.`id_producto`)) left join `venta` `v` on(`dv`.`id_venta` = `v`.`id_venta` and `v`.`estado` = 'REGISTRADA')) GROUP BY `p`.`id_producto`, `p`.`codigo`, `p`.`nombre` ;

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_dashboard_stock`
--
DROP TABLE IF EXISTS `vw_dashboard_stock`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_dashboard_stock`  AS SELECT count(0) AS `total_productos`, coalesce(sum(`producto`.`stock`),0) AS `unidades_stock`, coalesce(sum(`producto`.`stock` * `producto`.`precio_compra`),0) AS `valor_inventario`, sum(case when `producto`.`stock` <= floor(`producto`.`stock_minimo` / 2) then 1 else 0 end) AS `productos_criticos`, sum(case when `producto`.`stock` > floor(`producto`.`stock_minimo` / 2) and `producto`.`stock` <= `producto`.`stock_minimo` then 1 else 0 end) AS `productos_stock_bajo`, sum(case when `producto`.`stock` > `producto`.`stock_maximo` then 1 else 0 end) AS `productos_sobrestock` FROM `producto` WHERE `producto`.`estado` = 1 ;

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_dashboard_ventas_mes`
--
DROP TABLE IF EXISTS `vw_dashboard_ventas_mes`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_dashboard_ventas_mes`  AS SELECT date_format(`venta`.`fecha_venta`,'%Y-%m') AS `periodo`, count(0) AS `cantidad_ventas`, coalesce(sum(`venta`.`subtotal`),0) AS `subtotal`, coalesce(sum(`venta`.`impuesto`),0) AS `impuesto`, coalesce(sum(`venta`.`total`),0) AS `total` FROM `venta` WHERE `venta`.`estado` = 'REGISTRADA' GROUP BY date_format(`venta`.`fecha_venta`,'%Y-%m') ORDER BY date_format(`venta`.`fecha_venta`,'%Y-%m') ASC ;

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_inventario`
--
DROP TABLE IF EXISTS `vw_inventario`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_inventario`  AS SELECT `p`.`id_producto` AS `id_producto`, `p`.`codigo` AS `codigo`, `p`.`nombre` AS `producto`, `c`.`nombre` AS `categoria`, `pr`.`razon_social` AS `proveedor`, `p`.`precio_compra` AS `precio_compra`, `p`.`precio_venta` AS `precio_venta`, `p`.`stock` AS `stock`, `p`.`stock_minimo` AS `stock_minimo`, `p`.`stock_maximo` AS `stock_maximo`, CASE WHEN `p`.`stock` <= floor(`p`.`stock_minimo` / 2) THEN 'CRITICO' WHEN `p`.`stock` <= `p`.`stock_minimo` THEN 'BAJO' WHEN `p`.`stock` > `p`.`stock_maximo` THEN 'SOBRESTOCK' ELSE 'NORMAL' END AS `estado_stock`, round(`p`.`stock` * `p`.`precio_compra`,2) AS `valor_inventario` FROM ((`producto` `p` join `categoria` `c` on(`p`.`id_categoria` = `c`.`id_categoria`)) join `proveedor` `pr` on(`p`.`id_proveedor` = `pr`.`id_proveedor`)) WHERE `p`.`estado` = 1 ;

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_kardex`
--
DROP TABLE IF EXISTS `vw_kardex`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_kardex`  AS SELECT `m`.`id_movimiento` AS `id_movimiento`, `m`.`fecha_movimiento` AS `fecha_movimiento`, `p`.`codigo` AS `codigo`, `p`.`nombre` AS `producto`, `m`.`tipo_movimiento` AS `tipo_movimiento`, `m`.`origen` AS `origen`, `m`.`referencia` AS `referencia`, `m`.`cantidad` AS `cantidad`, `m`.`stock_anterior` AS `stock_anterior`, `m`.`stock_nuevo` AS `stock_nuevo`, `m`.`observacion` AS `observacion`, `u`.`nombre_completo` AS `usuario` FROM ((`movimiento_inventario` `m` join `producto` `p` on(`m`.`id_producto` = `p`.`id_producto`)) left join `usuario` `u` on(`m`.`id_usuario` = `u`.`id_usuario`)) ;

-- --------------------------------------------------------

--
-- Estructura para la vista `vw_ventas_resumen`
--
DROP TABLE IF EXISTS `vw_ventas_resumen`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `vw_ventas_resumen`  AS SELECT `v`.`id_venta` AS `id_venta`, `v`.`numero_venta` AS `numero_venta`, `v`.`fecha_venta` AS `fecha_venta`, coalesce(`c`.`nombre_completo`,'CLIENTE GENERAL') AS `cliente`, `u`.`nombre_completo` AS `vendedor`, `v`.`metodo_pago` AS `metodo_pago`, `v`.`subtotal` AS `subtotal`, `v`.`impuesto` AS `impuesto`, `v`.`total` AS `total`, `v`.`estado` AS `estado` FROM ((`venta` `v` left join `cliente` `c` on(`v`.`id_cliente` = `c`.`id_cliente`)) join `usuario` `u` on(`v`.`id_usuario` = `u`.`id_usuario`)) ;

--
-- Índices para tablas volcadas
--

--
-- Indices de la tabla `alerta`
--
ALTER TABLE `alerta`
  ADD PRIMARY KEY (`id_alerta`),
  ADD KEY `idx_alerta_producto` (`id_producto`),
  ADD KEY `idx_alerta_estado` (`estado`);

--
-- Indices de la tabla `categoria`
--
ALTER TABLE `categoria`
  ADD PRIMARY KEY (`id_categoria`),
  ADD UNIQUE KEY `uk_categoria_nombre` (`nombre`);

--
-- Indices de la tabla `cliente`
--
ALTER TABLE `cliente`
  ADD PRIMARY KEY (`id_cliente`),
  ADD UNIQUE KEY `uk_cliente_documento` (`documento`);

--
-- Indices de la tabla `compra`
--
ALTER TABLE `compra`
  ADD PRIMARY KEY (`id_compra`),
  ADD UNIQUE KEY `uk_compra_numero` (`numero_compra`),
  ADD KEY `idx_compra_proveedor` (`id_proveedor`),
  ADD KEY `idx_compra_usuario` (`id_usuario`),
  ADD KEY `idx_compra_fecha` (`fecha_compra`);

--
-- Indices de la tabla `detalle_compra`
--
ALTER TABLE `detalle_compra`
  ADD PRIMARY KEY (`id_detalle_compra`),
  ADD KEY `idx_detalle_compra_compra` (`id_compra`),
  ADD KEY `idx_detalle_compra_producto` (`id_producto`);

--
-- Indices de la tabla `detalle_venta`
--
ALTER TABLE `detalle_venta`
  ADD PRIMARY KEY (`id_detalle_venta`),
  ADD KEY `idx_detalle_venta_venta` (`id_venta`),
  ADD KEY `idx_detalle_venta_producto` (`id_producto`);

--
-- Indices de la tabla `movimiento_inventario`
--
ALTER TABLE `movimiento_inventario`
  ADD PRIMARY KEY (`id_movimiento`),
  ADD KEY `idx_movimiento_producto_fecha` (`id_producto`,`fecha_movimiento`),
  ADD KEY `idx_movimiento_usuario` (`id_usuario`);

--
-- Indices de la tabla `prediccion`
--
ALTER TABLE `prediccion`
  ADD PRIMARY KEY (`id_prediccion`),
  ADD KEY `idx_prediccion_producto` (`id_producto`);

--
-- Indices de la tabla `producto`
--
ALTER TABLE `producto`
  ADD PRIMARY KEY (`id_producto`),
  ADD UNIQUE KEY `uk_producto_codigo` (`codigo`),
  ADD KEY `idx_producto_nombre` (`nombre`),
  ADD KEY `idx_producto_categoria` (`id_categoria`),
  ADD KEY `idx_producto_proveedor` (`id_proveedor`);

--
-- Indices de la tabla `proveedor`
--
ALTER TABLE `proveedor`
  ADD PRIMARY KEY (`id_proveedor`),
  ADD UNIQUE KEY `uk_proveedor_ruc` (`ruc`);

--
-- Indices de la tabla `rol`
--
ALTER TABLE `rol`
  ADD PRIMARY KEY (`id_rol`),
  ADD UNIQUE KEY `uk_rol_nombre` (`nombre`);

--
-- Indices de la tabla `usuario`
--
ALTER TABLE `usuario`
  ADD PRIMARY KEY (`id_usuario`),
  ADD UNIQUE KEY `uk_usuario_usuario` (`usuario`),
  ADD KEY `idx_usuario_rol` (`id_rol`);

--
-- Indices de la tabla `venta`
--
ALTER TABLE `venta`
  ADD PRIMARY KEY (`id_venta`),
  ADD UNIQUE KEY `uk_venta_numero` (`numero_venta`),
  ADD KEY `idx_venta_cliente` (`id_cliente`),
  ADD KEY `idx_venta_usuario` (`id_usuario`),
  ADD KEY `idx_venta_fecha` (`fecha_venta`);

--
-- AUTO_INCREMENT de las tablas volcadas
--

--
-- AUTO_INCREMENT de la tabla `alerta`
--
ALTER TABLE `alerta`
  MODIFY `id_alerta` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=2;

--
-- AUTO_INCREMENT de la tabla `categoria`
--
ALTER TABLE `categoria`
  MODIFY `id_categoria` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

--
-- AUTO_INCREMENT de la tabla `cliente`
--
ALTER TABLE `cliente`
  MODIFY `id_cliente` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT de la tabla `compra`
--
ALTER TABLE `compra`
  MODIFY `id_compra` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT de la tabla `detalle_compra`
--
ALTER TABLE `detalle_compra`
  MODIFY `id_detalle_compra` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT de la tabla `detalle_venta`
--
ALTER TABLE `detalle_venta`
  MODIFY `id_detalle_venta` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=3;

--
-- AUTO_INCREMENT de la tabla `movimiento_inventario`
--
ALTER TABLE `movimiento_inventario`
  MODIFY `id_movimiento` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

--
-- AUTO_INCREMENT de la tabla `prediccion`
--
ALTER TABLE `prediccion`
  MODIFY `id_prediccion` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=46;

--
-- AUTO_INCREMENT de la tabla `producto`
--
ALTER TABLE `producto`
  MODIFY `id_producto` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=10;

--
-- AUTO_INCREMENT de la tabla `proveedor`
--
ALTER TABLE `proveedor`
  MODIFY `id_proveedor` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT de la tabla `rol`
--
ALTER TABLE `rol`
  MODIFY `id_rol` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT de la tabla `usuario`
--
ALTER TABLE `usuario`
  MODIFY `id_usuario` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

--
-- AUTO_INCREMENT de la tabla `venta`
--
ALTER TABLE `venta`
  MODIFY `id_venta` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=3;

--
-- Restricciones para tablas volcadas
--

--
-- Filtros para la tabla `alerta`
--
ALTER TABLE `alerta`
  ADD CONSTRAINT `fk_alerta_producto` FOREIGN KEY (`id_producto`) REFERENCES `producto` (`id_producto`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Filtros para la tabla `compra`
--
ALTER TABLE `compra`
  ADD CONSTRAINT `fk_compra_proveedor` FOREIGN KEY (`id_proveedor`) REFERENCES `proveedor` (`id_proveedor`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_compra_usuario` FOREIGN KEY (`id_usuario`) REFERENCES `usuario` (`id_usuario`) ON UPDATE CASCADE;

--
-- Filtros para la tabla `detalle_compra`
--
ALTER TABLE `detalle_compra`
  ADD CONSTRAINT `fk_detalle_compra_compra` FOREIGN KEY (`id_compra`) REFERENCES `compra` (`id_compra`) ON DELETE CASCADE ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_detalle_compra_producto` FOREIGN KEY (`id_producto`) REFERENCES `producto` (`id_producto`) ON UPDATE CASCADE;

--
-- Filtros para la tabla `detalle_venta`
--
ALTER TABLE `detalle_venta`
  ADD CONSTRAINT `fk_detalle_venta_producto` FOREIGN KEY (`id_producto`) REFERENCES `producto` (`id_producto`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_detalle_venta_venta` FOREIGN KEY (`id_venta`) REFERENCES `venta` (`id_venta`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Filtros para la tabla `movimiento_inventario`
--
ALTER TABLE `movimiento_inventario`
  ADD CONSTRAINT `fk_movimiento_producto` FOREIGN KEY (`id_producto`) REFERENCES `producto` (`id_producto`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_movimiento_usuario` FOREIGN KEY (`id_usuario`) REFERENCES `usuario` (`id_usuario`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Filtros para la tabla `prediccion`
--
ALTER TABLE `prediccion`
  ADD CONSTRAINT `fk_prediccion_producto` FOREIGN KEY (`id_producto`) REFERENCES `producto` (`id_producto`) ON DELETE CASCADE ON UPDATE CASCADE;

--
-- Filtros para la tabla `producto`
--
ALTER TABLE `producto`
  ADD CONSTRAINT `fk_producto_categoria` FOREIGN KEY (`id_categoria`) REFERENCES `categoria` (`id_categoria`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_producto_proveedor` FOREIGN KEY (`id_proveedor`) REFERENCES `proveedor` (`id_proveedor`) ON UPDATE CASCADE;

--
-- Filtros para la tabla `usuario`
--
ALTER TABLE `usuario`
  ADD CONSTRAINT `fk_usuario_rol` FOREIGN KEY (`id_rol`) REFERENCES `rol` (`id_rol`) ON UPDATE CASCADE;

--
-- Filtros para la tabla `venta`
--
ALTER TABLE `venta`
  ADD CONSTRAINT `fk_venta_cliente` FOREIGN KEY (`id_cliente`) REFERENCES `cliente` (`id_cliente`) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_venta_usuario` FOREIGN KEY (`id_usuario`) REFERENCES `usuario` (`id_usuario`) ON UPDATE CASCADE;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
