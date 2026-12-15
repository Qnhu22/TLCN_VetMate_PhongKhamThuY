from flask import request

def page_info(total, per_page=10):
    pages=max(1,(total+per_page-1)//per_page)
    page=min(pages,max(1,request.args.get('page',1,type=int)))
    return dict(page=page,pages=pages,total=total,limit=per_page,offset=(page-1)*per_page)
