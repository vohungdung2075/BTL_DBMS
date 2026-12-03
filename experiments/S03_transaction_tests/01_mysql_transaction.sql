-- ============================================================================
-- CHUYÊN ĐỀ S03: XỬ LÝ GIAO DỊCH (TRANSACTION MANAGEMENT - ACID)
-- ============================================================================

-- BƯỚC 1: CHUẨN BỊ MÔI TRƯỜNG THỰC NGHIỆM DEMO
CREATE DATABASE IF NOT EXISTS greenmart_n3_transaction_demo
  DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE greenmart_n3_transaction_demo;

DROP PROCEDURE IF EXISTS sp_n3_demo_rollback_fk_error;
DROP TABLE IF EXISTS n3_demo_order_details;
DROP TABLE IF EXISTS n3_demo_orders;
DROP TABLE IF EXISTS n3_demo_products;

-- Bảng sản phẩm (InnoDB hỗ trợ ACID, Row-level Lock, Undo/Redo Log)
CREATE TABLE n3_demo_products (
    id INT NOT NULL PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    price INT NOT NULL,
    stock_quantity INT NOT NULL
) ENGINE = InnoDB;

-- Bảng đơn hàng
CREATE TABLE n3_demo_orders (
    id INT AUTO_INCREMENT PRIMARY KEY,
    order_code VARCHAR(32) NOT NULL UNIQUE,
    user_id INT NOT NULL,
    total_money INT NOT NULL,
    status ENUM('pending', 'processing', 'completed', 'cancelled') DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE = InnoDB;

-- Bảng chi tiết đơn hàng (Khóa ngoại đảm bảo tính toàn vẹn tham chiếu)
CREATE TABLE n3_demo_order_details (
    id INT AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    product_id INT NOT NULL,
    price INT NOT NULL,
    quantity INT NOT NULL,
    CONSTRAINT fk_n3_product FOREIGN KEY (product_id) REFERENCES n3_demo_products(id) ON DELETE CASCADE,
    CONSTRAINT fk_n3_order FOREIGN KEY (order_id) REFERENCES n3_demo_orders(id) ON DELETE CASCADE
) ENGINE = InnoDB;

-- Khởi tạo 2 sản phẩm mẫu (SP #1 kho = 10, SP #2 kho = 2)
INSERT INTO n3_demo_products (id, name, price, stock_quantity) VALUES
(1, 'Ống hút tre thân thiện', 10000, 10),
(2, 'Bình nước giữ nhiệt tre', 120000, 2);

-- Kiểm tra trạng thái ban đầu: SP #1 = 10, SP #2 = 2
SELECT * FROM n3_demo_products;

-- ============================================================================
-- THỰC NGHIỆM 1: GIAO DỊCH THÀNH CÔNG (COMMIT - DURABILITY & CONSISTENCY)
-- Mô phỏng: Khách hàng #101 đặt đơn 'ORD-001' mua 3 Ống hút tre.
-- ============================================================================

START TRANSACTION;

-- 1.1 Khóa bi quan dòng sản phẩm và kiểm tra tồn kho
SELECT id, stock_quantity FROM n3_demo_products WHERE id = 1 LIMIT 1 FOR UPDATE;

-- 1.2 Tạo đơn hàng mới
INSERT INTO n3_demo_orders (order_code, user_id, total_money)
VALUES ('ORD-001', 101, 30000);
SET @new_order_id = LAST_INSERT_ID();

-- 1.3 Thêm chi tiết đơn hàng
INSERT INTO n3_demo_order_details (order_id, product_id, price, quantity)
VALUES (@new_order_id, 1, 10000, 3);

-- 1.4 Trừ tồn kho trong cùng transaction
UPDATE n3_demo_products
SET stock_quantity = stock_quantity - 3
WHERE id = 1 AND stock_quantity >= 3;

-- 1.5 Xác nhận giao dịch vĩnh viễn (COMMIT)
COMMIT;

-- Kiểm chứng Thực nghiệm 1:
-- Tồn kho SP #1 phải giảm từ 10 xuống 7; đơn 'ORD-001' và chi tiết đã tồn tại.
SELECT * FROM n3_demo_products WHERE id = 1;
SELECT * FROM n3_demo_orders WHERE order_code = 'ORD-001';
SELECT * FROM n3_demo_order_details WHERE order_id = @new_order_id;

-- ============================================================================
-- THỰC NGHIỆM 2: GIAO DỊCH GẶP LỖI THẬT & TỰ ĐỘNG ROLLBACK (ATOMICITY)
-- Mô phỏng: Đang tạo đơn 'ORD-FAIL' (đã INSERT đơn và trừ 5 cái kho SP #1),
--           đến bước chèn chi tiết đơn hàng thì cố tình chèn product_id = 9999
--           vi phạm Foreign Key -> SQL ném ngoại lệ thật -> Handler tự ROLLBACK!
-- ============================================================================

DELIMITER $$
CREATE PROCEDURE sp_n3_demo_rollback_fk_error()
BEGIN
    DECLARE v_order_id INT;
    DECLARE v_err_msg TEXT DEFAULT '';
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_err_msg = MESSAGE_TEXT;
        ROLLBACK;
        SELECT 'ROLLED_BACK' AS tx_result, v_err_msg AS sql_error_message;
    END;

    START TRANSACTION;

    -- 2.1 Tạo đơn hàng (chưa commit)
    INSERT INTO n3_demo_orders (order_code, user_id, total_money)
    VALUES ('ORD-FAIL', 102, 50000);
    SET v_order_id = LAST_INSERT_ID();

    -- 2.2 Trừ kho SP #1 trước 5 cái (tạm thời trong transaction còn 2)
    UPDATE n3_demo_products
    SET stock_quantity = stock_quantity - 5
    WHERE id = 1 AND stock_quantity >= 5;

    -- 2.3 CỐ TÌNH GÂY LỖI THẬT: product_id = 9999 không tồn tại -> Vi phạm FK!
    INSERT INTO n3_demo_order_details (order_id, product_id, price, quantity)
    VALUES (v_order_id, 9999, 10000, 5);

    COMMIT;
    SELECT 'COMMITTED' AS tx_result, '' AS sql_error_message;
END$$
DELIMITER ;

-- Thực thi ca lỗi thật:
CALL sp_n3_demo_rollback_fk_error();

-- Kiểm chứng Thực nghiệm 2:
-- 1) Tồn kho SP #1 VẪN LÀ 7 (không bị trừ mất 5 cái).
-- 2) Đơn hàng 'ORD-FAIL' KHÔNG TỒN TẠI (0 dòng rác).
SELECT * FROM n3_demo_products WHERE id = 1;
SELECT * FROM n3_demo_orders WHERE order_code = 'ORD-FAIL';

-- ============================================================================
-- THỰC NGHIỆM 3: HỦY ĐƠN HÀNG VÀ HOÀN TỒN KHO ĐÚNG 1 LẦN (ACID)
-- Mô phỏng: Hủy đơn 'ORD-001' (đã mua 3 cái) -> status = 'cancelled', kho 7 -> 10.
-- ============================================================================

START TRANSACTION;

-- 3.1 Khóa dòng đơn hàng bằng FOR UPDATE để ngăn hủy trùng 2 lần
SELECT id, status FROM n3_demo_orders WHERE order_code = 'ORD-001' LIMIT 1 FOR UPDATE;

-- 3.2 Đổi trạng thái đơn hàng sang cancelled và hoàn tồn kho trong cùng 1 câu lệnh nguyên tử
-- (chỉ khớp khi đơn đang pending -> chạy lặp lại lần 2 sẽ ảnh hưởng 0 dòng, chống hoàn kho trùng)
UPDATE n3_demo_orders o
JOIN n3_demo_order_details od ON od.order_id = o.id
JOIN n3_demo_products p ON p.id = od.product_id
SET o.status = 'cancelled',
    p.stock_quantity = p.stock_quantity + od.quantity
WHERE o.order_code = 'ORD-001' AND o.status = 'pending';

COMMIT;

-- Kiểm chứng Thực nghiệm 3:
-- Trạng thái đơn 'ORD-001' = 'cancelled', tồn kho SP #1 được hoàn từ 7 về đúng 10!
SELECT * FROM n3_demo_products WHERE id = 1;
SELECT * FROM n3_demo_orders WHERE order_code = 'ORD-001';


