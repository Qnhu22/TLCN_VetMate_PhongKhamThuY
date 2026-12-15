BEGIN;
INSERT INTO billing."shopVouchers" (code,name,kind,value,"maxDiscount","minSubtotal","collectFrom","collectUntil","validFrom","validUntil","usageLimit",fulfillment)
SELECT code,name,kind,value,cap,minimum,now()-interval '1 day',now()+interval '30 days',now()-interval '1 day',now()+interval '30 days',100,fulfillment FROM (VALUES
('PETDEC15','Giảm 15% tiền hàng','PRODUCT_PERCENT',15,50000,200000,'ALL'),
('PET30K','Giảm 30.000 đ','PRODUCT_FIXED',30000,NULL,150000,'ALL'),
('PETSHIP25','Giảm phí ship 25.000 đ','SHIPPING_FIXED',25000,NULL,100000,'DELIVERY'),
('SHIP50','Giảm 50% phí ship','SHIPPING_PERCENT',50,25000,100000,'DELIVERY'),
('PETTEST','Giảm 1.000 đ kiểm thử','PRODUCT_FIXED',1000,NULL,10000,'ALL')) AS v(code,name,kind,value,cap,minimum,fulfillment) ON CONFLICT(code) DO NOTHING;
COMMIT;
