// ============================================================================
// CHUYÊN ĐỀ S03: XỬ LÝ GIAO DỊCH (TRANSACTION MANAGEMENT - ACID)
// ============================================================================

// BƯỚC 1: DỌN DẸP DỮ LIỆU CŨ VÀ TẠO RÀNG BUỘC DUY NHẤT (UNIQUE CONSTRAINT)
MATCH (p:N3DemoProduct) DETACH DELETE p;
MATCH (o:N3DemoOrder) DETACH DELETE o;
DROP CONSTRAINT n3_order_code_unique IF EXISTS;

CREATE CONSTRAINT n3_order_code_unique IF NOT EXISTS
FOR (o:N3DemoOrder) REQUIRE o.code IS UNIQUE;

// Khởi tạo 2 sản phẩm mẫu (SP #1 kho = 10, SP #2 kho = 2)
CREATE (:N3DemoProduct {id: 1, name: 'Ống hút tre thân thiện', stock_quantity: 10, price: 10000});
CREATE (:N3DemoProduct {id: 2, name: 'Bình nước giữ nhiệt tre', stock_quantity: 2, price: 120000});

// Kiểm tra trạng thái ban đầu: SP #1 = 10, SP #2 = 2
MATCH (p:N3DemoProduct) RETURN p.id, p.name, p.stock_quantity ORDER BY p.id;

// ============================================================================
// THỰC NGHIỆM 1: GIAO DỊCH THÀNH CÔNG (COMMIT - DURABILITY & CONSISTENCY)
// Mô phỏng: Khách hàng #101 đặt đơn 'ORD-001' mua 3 Ống hút tre.
// Neo4j thực thi toàn bộ khối lệnh sau trong 1 Transaction ACID nguyên tử.
// ============================================================================

MATCH (p:N3DemoProduct {id: 1})
WHERE p.stock_quantity >= 3
SET p.stock_quantity = p.stock_quantity - 3
CREATE (o:N3DemoOrder {
    code: 'ORD-001',
    user_id: 101,
    status: 'pending',
    total_money: 30000,
    created_at: datetime()
})
CREATE (o)-[:CONTAINS {quantity: 3, price: 10000}]->(p)
RETURN o.code AS order_code, o.status AS status, p.stock_quantity AS remaining_stock;

// Kiểm chứng Thực nghiệm 1:
// Đơn 'ORD-001' đã tạo và tồn kho SP #1 còn đúng 7.
MATCH (o:N3DemoOrder)-[r:CONTAINS]->(p:N3DemoProduct)
RETURN o.code, o.status, p.name, r.quantity, p.stock_quantity;

// ============================================================================
// THỰC NGHIỆM 2A (Chạy trên Neo4j Browser - Implicit Transaction nguyên tử):
// GIAO DỊCH THẤT BÀI VÀ TỰ ĐỘNG ROLLBACK KHI VI PHẠM RÀNG BUỘC (ATOMICITY)
// Mô phỏng: Trừ kho SP #1 đi 5 cái rồi cố tình tạo đơn trùng mã 'ORD-001'.
// Neo4j ném lỗi thật: ConstraintValidationFailed -> tự động ROLLBACK toàn bộ!
// ============================================================================

MATCH (p:N3DemoProduct {id: 1})
SET p.stock_quantity = p.stock_quantity - 5
CREATE (o:N3DemoOrder {code: 'ORD-001', user_id: 102, status: 'pending', total_money: 50000})
CREATE (o)-[:CONTAINS {quantity: 5, price: 10000}]->(p);

// Kiểm chứng Thực nghiệm 2A:
// Tồn kho SP #1 VẪN LÀ 7 (không bị trừ xuống 2), số đơn vẫn chỉ là 1!
MATCH (p:N3DemoProduct {id: 1}) RETURN p.id, p.name, p.stock_quantity;
MATCH (o:N3DemoOrder) RETURN count(o) AS total_orders;

// ============================================================================
// THỰC NGHIỆM 2B (Chạy trên cypher-shell - Explicit Transaction nhiều câu lệnh):
// Đối xứng hoàn toàn với START TRANSACTION ... ROLLBACK trên MySQL!
// (Lưu ý: các lệnh :begin / :rollback chỉ chạy trong cypher-shell,
//  hoặc chạy tự động qua HTTP Transaction API trong 03_run_transaction_benchmark.php)
// ============================================================================
// :begin
// MATCH (p:N3DemoProduct {id: 1}) SET p.stock_quantity = p.stock_quantity - 5;
// CREATE (o:N3DemoOrder {code: 'ORD-EXPLICIT-FAIL', user_id: 103, status: 'pending', total_money: 50000});
// :rollback
// MATCH (p:N3DemoProduct {id: 1}) RETURN p.stock_quantity;  // Vẫn là 7!
// MATCH (o:N3DemoOrder {code: 'ORD-EXPLICIT-FAIL'}) RETURN count(o);  // Bằng 0!

// ============================================================================
// THỰC NGHIỆM 3: HỦY ĐƠN HÀNG VÀ HOÀN TỒN KHO ĐÚNG 1 LẦN TRÊN GRAPH
// Mô phỏng: Hủy đơn 'ORD-001' (status = 'pending') -> đổi sang 'cancelled' & cộng +3
// ============================================================================

MATCH (o:N3DemoOrder {code: 'ORD-001'})-[r:CONTAINS]->(p:N3DemoProduct)
WHERE o.status = 'pending'
SET o.status = 'cancelled'
SET p.stock_quantity = p.stock_quantity + r.quantity
RETURN o.code AS order_code, o.status AS new_status, p.stock_quantity AS restored_stock;

// Thử chạy lại lệnh hủy lần 2 -> không khớp WHERE o.status = 'pending' -> 0 dòng đổi (không hoàn kho trùng!)
MATCH (o:N3DemoOrder {code: 'ORD-001'})-[r:CONTAINS]->(p:N3DemoProduct)
WHERE o.status = 'pending'
SET o.status = 'cancelled'
SET p.stock_quantity = p.stock_quantity + r.quantity
RETURN o.code AS order_code, p.stock_quantity AS restored_stock;

// Kiểm chứng cuối: Trạng thái đơn = 'cancelled', tồn kho SP #1 được hoàn về đúng 10!
MATCH (o:N3DemoOrder {code: 'ORD-001'})-[r:CONTAINS]->(p:N3DemoProduct)
RETURN o.code, o.status, p.stock_quantity;


