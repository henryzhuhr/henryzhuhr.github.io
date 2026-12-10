USE playground;
SET NAMES utf8mb4;

-- 每次运行会清空并重建百万行实验表。
DROP TABLE IF EXISTS products_million;

CREATE TABLE products_million (
    id          INT UNSIGNED PRIMARY KEY                                      COMMENT '商品主键',
    sku         VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL    COMMENT '商品 SKU 编码',
    name        VARCHAR(100) NOT NULL                                         COMMENT '商品名称',
    price       DECIMAL(10, 2) NOT NULL                                       COMMENT '销售价格',
    stock       INT UNSIGNED NOT NULL                                         COMMENT '库存数量',
    brand       VARCHAR(80)                                                   COMMENT '商品品牌',
    category_id SMALLINT UNSIGNED                                             COMMENT '分类 ID',
    supplier_id INT UNSIGNED                                                  COMMENT '供应商 ID',
    cost        DECIMAL(10, 2)                                                COMMENT '商品成本',
    weight_g    INT UNSIGNED                                                  COMMENT '商品重量（克）',
    status      ENUM('active', 'inactive', 'draft')                           COMMENT '商品状态：active 在售，inactive 停售，draft 草稿',
    image_url   VARCHAR(255)                                                  COMMENT '主图 URL',
    attributes  JSON                                                          COMMENT '商品属性 JSON',
    description TEXT                                                          COMMENT '商品详情描述',
    created_at  DATETIME                                                      COMMENT '创建时间',
    updated_at  DATETIME                                                      COMMENT '更新时间',
    deleted_at  DATETIME                                                      COMMENT '软删除时间，NULL 表示未删除',
    -- 唯一索引用于 SKU 定位实验；读取名称和价格时需要回表。
    UNIQUE KEY uk_products_sku (sku),
    -- 分类索引用于对比只读取主键的覆盖查询与读取详情的回表查询。
    KEY idx_products_category (category_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='百万行商品查询实验表';

-- 六位十进制数字组合生成 0～999999，再按主键顺序写入。
INSERT INTO products_million (
    id, sku, name, price, stock, brand, category_id, supplier_id, cost,
    weight_g, status, image_url, attributes, description,
    created_at, updated_at, deleted_at
)
WITH digits AS (
    SELECT 0 AS d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3
    UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6
    UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9
),
numbers AS (
    SELECT a.d + 10 * b.d + 100 * c.d + 1000 * d.d
               + 10000 * e.d + 100000 * f.d AS n
    FROM digits AS a
    CROSS JOIN digits AS b
    CROSS JOIN digits AS c
    CROSS JOIN digits AS d
    CROSS JOIN digits AS e
    CROSS JOIN digits AS f
),
seed AS (
    SELECT n + 1 AS id, LPAD(n + 1, 7, '0') AS suffix,
           (MOD(n, 100000) + 1) / 100 AS price, MOD(n, 501) AS stock,
           DATE_ADD('2024-01-01 00:00:00', INTERVAL MOD(n + 1, 730) DAY) AS created_at
    FROM numbers
)
SELECT id, CONCAT('SKU-', suffix), CONCAT('商品-', suffix), price, stock,
       CONCAT('Brand-', LPAD(MOD(id, 200) + 1, 3, '0')),
       MOD(id, 80) + 1, MOD(id, 1200) + 1, ROUND(price * 0.6, 2),
       MOD(id * 17, 9500) + 50,
       CASE WHEN MOD(id, 20) = 0 THEN 'inactive'
            WHEN MOD(id, 20) = 1 THEN 'draft'
            ELSE 'active' END,
       CONCAT('https://example.invalid/catalog/SKU-', suffix, '/main.webp'),
       JSON_OBJECT(
           'color', ELT(MOD(id, 4) + 1, 'black', 'white', 'silver', 'blue'),
           'material', ELT(MOD(id, 3) + 1, 'plastic', 'steel', 'aluminum'),
           'package', JSON_OBJECT('width_mm', MOD(id, 200) + 40, 'height_mm', MOD(id, 100) + 20),
           'warranty_months', 12
       ),
       CONCAT(
           '商品-', suffix, '。规格和包装信息以商品详情为准。',
           REPEAT('适用于日常办公与家庭场景。发货前请核对型号、颜色、尺寸和配件清单。', 7)
       ),
       created_at,
       DATE_ADD(created_at, INTERVAL MOD(id, 48) HOUR),
       CASE WHEN MOD(id, 20) = 0 THEN DATE_ADD(created_at, INTERVAL MOD(id, 48) HOUR) END
FROM seed
ORDER BY id;

SELECT COUNT(*) AS exact_rows, COUNT(deleted_at) AS soft_deleted_rows,
       ROUND(AVG(OCTET_LENGTH(description)), 2) AS avg_description_bytes
FROM products_million;

ANALYZE TABLE products_million;
SET SESSION information_schema_stats_expiry = 0;
SELECT DATA_LENGTH AS clustered_bytes, INDEX_LENGTH AS secondary_bytes,
       ROUND((DATA_LENGTH + INDEX_LENGTH) / 1048576, 2) AS total_mib
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'products_million';

-- 对同一件商品比较主键、SKU 二级索引与全表扫描。
EXPLAIN ANALYZE
SELECT name, price FROM products_million WHERE id = 500000;

EXPLAIN ANALYZE
SELECT name, price FROM products_million WHERE sku = 'SKU-0500000';

EXPLAIN ANALYZE
SELECT name, price FROM products_million WHERE name = '商品-0500000';

-- 要同时匹配主键 id 和商品编号 sku，用 AND：
EXPLAIN
SELECT name, price FROM products_million WHERE id = 500000 AND sku = 'SKU-0500000';

-- 同一分类内对比覆盖索引与回表。
EXPLAIN ANALYZE
SELECT id FROM products_million WHERE category_id = 7;

EXPLAIN ANALYZE
SELECT id, name, price, stock, description
FROM products_million
WHERE category_id = 7;
